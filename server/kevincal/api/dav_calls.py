"""CalDAV (RFC 4791), with which other calendar apps read and change events.

They sign in with an app password. Calendars are made, renamed and deleted in this
app only: a calendar that is deleted can't be brought back."""

from ..store.dav_writer import CannotStore, ChangedSince
from .dav_answers import DavAnswer, DavProblem, answer_multistatus
from .dav_properties import (
    HOME_PATH,
    MOST_OBJECT_BYTES,
    OBJECT_TYPE,
    PRINCIPAL_PATH,
    ROOT_PATH,
    calendar_path,
    describe_calendar,
    describe_home,
    describe_object,
    describe_person,
    object_path,
    write_etag,
)
from .dav_reports import answer_report, make_sync_token
from .dav_xml import (
    CALDAV,
    DAV,
    UnreadableXml,
    list_asked_properties,
    make_element,
    make_href,
    read_xml,
    write_properties,
    write_property_status,
)

DAV_PATH = "/dav"
WELL_KNOWN_PATH = "/.well-known/caldav"

CALENDAR_TEMPLATE = HOME_PATH + "{id}/"
OBJECT_TEMPLATE = CALENDAR_TEMPLATE + "{name}"

MOST_XML_BYTES = 2 * 1024 * 1024


def _read_request(request):
    """Returns the root element of the request's XML, or None without any."""
    has_body = request.headers.get("Content-Length", "0") != "0"
    if not has_body:
        return None
    try:
        return read_xml(request.read_body(MOST_XML_BYTES))
    except UnreadableXml:
        raise DavProblem(400) from None


def _wants_children(request):
    """Returns whether an app also asks about what is inside a folder."""
    depth = request.headers.get("Depth", "infinity")
    if depth not in ("0", "1"):
        raise DavProblem(403, DAV + "propfind-finite-depth")
    return depth == "1"


def find_start(request):
    """OPTIONS and PROPFIND of /.well-known/caldav, without a login"""
    address = ROOT_PATH
    scheme = request.headers.get("X-Forwarded-Proto")
    if scheme in ("http", "https"):
        # Calendar on a Mac doesn't follow an address without a host.
        address = f"{scheme}://{request.headers.get('Host', '')}{ROOT_PATH}"
    answer = DavAnswer()
    answer.headers["Location"] = address
    return 301, answer


def get_options(request):
    """OPTIONS"""
    methods = [method for method, template, _answer in ROUTES if template == request.route_template]
    answer = DavAnswer()
    answer.headers["Allow"] = ", ".join(methods)
    return 200, answer


def find_root(request):
    """PROPFIND /dav/"""
    asked_tags = list_asked_properties(_read_request(request))
    properties = describe_person(request.person, is_principal=False)
    return answer_multistatus([write_properties(ROOT_PATH, properties, asked_tags)])


def find_principal(request):
    """PROPFIND /dav/principal/"""
    asked_tags = list_asked_properties(_read_request(request))
    properties = describe_person(request.person, is_principal=True)
    return answer_multistatus([write_properties(PRINCIPAL_PATH, properties, asked_tags)])


def find_calendars(request):
    """PROPFIND /dav/calendars/"""
    asked_tags = list_asked_properties(_read_request(request))
    responses = [write_properties(HOME_PATH, describe_home(), asked_tags)]
    if _wants_children(request):
        services = request.services
        time_zone = services.people.settings(request.person.id).time_zone
        for calendar in services.calendars.list(request.person.id, time_zone):
            responses.append(_describe_calendar(request, calendar, asked_tags))
    return answer_multistatus(responses)


def find_events(request):
    """PROPFIND /dav/calendars/{id}/"""
    asked_tags = list_asked_properties(_read_request(request))
    services = request.services
    calendar_id = request.path_values["id"]
    wants_children = _wants_children(request)
    with services.database.transaction():
        calendar = services.calendars.get(request.person.id, calendar_id)
        responses = [_describe_calendar(request, calendar, asked_tags)]
        dav_objects = []
        if wants_children:
            dav_objects = services.dav_objects.list(request.person.id, calendar_id)
    for dav_object in dav_objects:
        path = object_path(calendar_id, dav_object.name)
        responses.append(write_properties(path, describe_object(dav_object), asked_tags))
    return answer_multistatus(responses)


def _describe_calendar(request, calendar, asked_tags):
    """Returns the response element about a calendar."""
    properties = describe_calendar(calendar, make_sync_token(request, calendar.id))
    return write_properties(calendar_path(calendar.id), properties, asked_tags)


def report_events(request):
    """REPORT /dav/calendars/{id}/"""
    calendar_id = request.path_values["id"]
    request.services.calendars.get(request.person.id, calendar_id)
    report = _read_request(request)
    if report is None:
        raise DavProblem(400)
    return answer_report(request, calendar_id, report)


def refuse_changes(request):
    """PROPPATCH /dav/calendars/{id}/

    Some apps send a colour or an order of their own when they start. They go on
    when each of these is refused by itself."""
    calendar_id = request.path_values["id"]
    request.services.calendars.get(request.person.id, calendar_id)
    update = _read_request(request)
    refused_properties = []
    if update is not None:
        for properties in update.iter(DAV + "prop"):
            refused_properties += [make_element(element.tag) for element in properties]
    response = make_element(DAV + "response", children=[
        make_href(calendar_path(calendar_id)),
        write_property_status("HTTP/1.1 403 Forbidden", refused_properties),
    ])
    return answer_multistatus([response])


def _find_object(request):
    """Returns the DavObject at the request's address."""
    dav_object = request.services.dav_objects.find(
        request.person.id, request.path_values["id"], request.path_values["name"])
    if dav_object is None:
        raise DavProblem(404)
    return dav_object


def find_event(request):
    """PROPFIND /dav/calendars/{id}/{name}"""
    asked_tags = list_asked_properties(_read_request(request))
    dav_object = _find_object(request)
    path = object_path(request.path_values["id"], dav_object.name)
    return answer_multistatus([write_properties(path, describe_object(dav_object), asked_tags)])


def get_event(request):
    """GET /dav/calendars/{id}/{name}"""
    services = request.services
    with services.database.transaction():
        dav_object = _find_object(request)
        contents = services.dav_objects.read(request.person.id, request.path_values["id"], [dav_object])
    answer = DavAnswer(contents[dav_object.event_id], OBJECT_TYPE)
    answer.headers["ETag"] = write_etag(dav_object)
    return 200, answer


def _make_expectation(request):
    """Returns what checks an event against the If-Match and If-None-Match of the
    request."""
    wanted_tags = _read_tags(request.headers.get("If-Match"))
    unwanted_tags = _read_tags(request.headers.get("If-None-Match"))

    def is_expected(dav_object):
        tags = set() if dav_object is None else {"*", write_etag(dav_object)}
        if wanted_tags and tags.isdisjoint(wanted_tags):
            return False
        return tags.isdisjoint(unwanted_tags)
    return is_expected


def _read_tags(header):
    """Returns the tags in a header. A proxy that packs answers puts W/ before them."""
    if header is None:
        return set()
    return {tag.strip().removeprefix("W/") for tag in header.split(",")}


def put_event(request):
    """PUT /dav/calendars/{id}/{name}

    The answer has no ETag, because the event is not kept byte for byte. The app
    then reads it again."""
    content = request.read_body(MOST_OBJECT_BYTES)
    try:
        is_new = request.services.dav_writer.put(
            request.person.id, request.path_values["id"], request.path_values["name"],
            content, _make_expectation(request))
    except ChangedSince:
        raise DavProblem(412) from None
    except CannotStore as problem:
        raise DavProblem(403, CALDAV + problem.condition) from None
    return 201 if is_new else 204, DavAnswer()


def delete_event(request):
    """DELETE /dav/calendars/{id}/{name}"""
    try:
        was_there = request.services.dav_writer.delete(
            request.person.id, request.path_values["id"], request.path_values["name"],
            _make_expectation(request))
    except ChangedSince:
        raise DavProblem(412) from None
    if not was_there:
        raise DavProblem(404)
    return 204, DavAnswer()


def _with_and_without_slash(routes):
    """Returns the routes of folders also for addresses without their last slash."""
    all_routes = []
    for method, template, answer in routes:
        all_routes.append((method, template, answer))
        all_routes.append((method, template.removesuffix("/"), answer))
    return all_routes


ROUTES = [
    ("GET", WELL_KNOWN_PATH, find_start),
    ("OPTIONS", WELL_KNOWN_PATH, find_start),
    ("PROPFIND", WELL_KNOWN_PATH, find_start),
    *_with_and_without_slash([
        ("OPTIONS", ROOT_PATH, get_options),
        ("PROPFIND", ROOT_PATH, find_root),
        ("OPTIONS", PRINCIPAL_PATH, get_options),
        ("PROPFIND", PRINCIPAL_PATH, find_principal),
        ("OPTIONS", HOME_PATH, get_options),
        ("PROPFIND", HOME_PATH, find_calendars),
        ("OPTIONS", CALENDAR_TEMPLATE, get_options),
        ("PROPFIND", CALENDAR_TEMPLATE, find_events),
        ("PROPPATCH", CALENDAR_TEMPLATE, refuse_changes),
        ("REPORT", CALENDAR_TEMPLATE, report_events),
    ]),
    ("OPTIONS", OBJECT_TEMPLATE, get_options),
    ("PROPFIND", OBJECT_TEMPLATE, find_event),
    ("GET", OBJECT_TEMPLATE, get_event),
    ("PUT", OBJECT_TEMPLATE, put_event),
    ("DELETE", OBJECT_TEMPLATE, delete_event),
]
