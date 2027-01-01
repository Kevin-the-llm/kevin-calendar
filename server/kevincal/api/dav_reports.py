"""The reports of CalDAV: which events changed, which happen in some days, and
what several of them say."""

import datetime
import urllib.parse

from .dav_answers import DavProblem, answer_multistatus
from .dav_properties import TOKEN_START, calendar_path, describe_object, object_path
from .dav_xml import CALDAV, DAV, list_asked_properties, write_gone, write_properties

CALENDAR_DATA = CALDAV + "calendar-data"
UTC_TIME = "%Y%m%dT%H%M%SZ"

# For a range that an app leaves open on one side.
FIRST_MOMENT = datetime.datetime(1900, 1, 1, tzinfo=datetime.UTC)
LAST_MOMENT = datetime.datetime(2200, 1, 1, tzinfo=datetime.UTC)


def make_sync_token(request, calendar_id):
    """Returns what an app sends back to get only the changes after now."""
    return TOKEN_START + request.services.dav_objects.make_token(request.person.id, calendar_id)


def answer_report(request, calendar_id, report):
    """Answers any report about a calendar."""
    if report.tag == CALDAV + "calendar-multiget":
        return _answer_multiget(request, calendar_id, report)
    if report.tag == CALDAV + "calendar-query":
        return _answer_query(request, calendar_id, report)
    if report.tag == DAV + "sync-collection":
        return _answer_sync(request, calendar_id, report)
    raise DavProblem(403, DAV + "supported-report")


def _answer_multiget(request, calendar_id, report):
    """Answers with the events at some addresses."""
    paths = [(element.text or "").strip() for element in report.findall(DAV + "href")]
    names_by_path = {}
    for path in paths:
        names_by_path[path] = _read_name(path, calendar_id)
    names = [name for name in names_by_path.values() if name is not None]
    found = request.services.dav_objects.find_all(request.person.id, calendar_id, names)
    responses = _describe_objects(request, calendar_id, list(found.values()), report)
    for path, name in names_by_path.items():
        if name not in found:
            responses.append(write_gone(path))
    return answer_multistatus(responses)


def _read_name(address, calendar_id):
    """Returns the name in the address of an event, or None when it is not in this
    calendar. An app may send the whole address or only the path."""
    path = urllib.parse.unquote(urllib.parse.urlsplit(address).path)
    folder = urllib.parse.unquote(calendar_path(calendar_id))
    return path.removeprefix(folder) if path.startswith(folder) else None


def _answer_query(request, calendar_id, report):
    """Answers with the events that fit a filter."""
    event_ids = _find_by_filter(request, calendar_id, report.find(CALDAV + "filter"))
    dav_objects = request.services.dav_objects.list(request.person.id, calendar_id, event_ids)
    return answer_multistatus(_describe_objects(request, calendar_id, dav_objects, report))


def _find_by_filter(request, calendar_id, filter_element):
    """Returns the ids of the events that fit, or None for all.

    A filter names VCALENDAR, in it perhaps VEVENT, and in that perhaps a range."""
    calendar_filter = _find_only_child(filter_element)
    if calendar_filter is None or calendar_filter.get("name") != "VCALENDAR":
        raise DavProblem(403, CALDAV + "valid-filter")
    component_filter = _find_only_child(calendar_filter)
    if component_filter is None:
        return None
    if component_filter.tag != CALDAV + "comp-filter":
        raise DavProblem(403, CALDAV + "supported-filter")
    if component_filter.get("name") != "VEVENT":
        # There are no tasks or notes here.
        return []
    time_range = _find_only_child(component_filter)
    if time_range is None:
        return None
    if time_range.tag != CALDAV + "time-range":
        raise DavProblem(403, CALDAV + "supported-filter")
    starts_at = _read_moment(time_range.get("start"), FIRST_MOMENT)
    ends_at = _read_moment(time_range.get("end"), LAST_MOMENT)
    if starts_at >= ends_at:
        raise DavProblem(403, CALDAV + "valid-filter")
    services = request.services
    time_zone = services.people.settings(request.person.id).time_zone
    return services.events.instances.list_ids_in_range(calendar_id, starts_at, ends_at, time_zone)


def _find_only_child(element):
    """Returns the element inside another, or None without one. This service can't
    combine several filters."""
    if element is None or len(element) == 0:
        return None
    if len(element) > 1:
        raise DavProblem(403, CALDAV + "supported-filter")
    return element[0]


def _read_moment(text, moment_when_open):
    """Reads a time like 20261225T130000Z, and keeps it in the years there are."""
    if text is None:
        return moment_when_open
    try:
        moment = datetime.datetime.strptime(text, UTC_TIME).replace(tzinfo=datetime.UTC)
    except ValueError:
        raise DavProblem(403, CALDAV + "valid-filter") from None
    return min(max(moment, FIRST_MOMENT), LAST_MOMENT)


def _answer_sync(request, calendar_id, report):
    """Answers with what changed since the token that an app got before."""
    services = request.services
    user_id = request.person.id
    old_token = (report.findtext(DAV + "sync-token") or "").strip()
    # A change between the two would be in neither this answer nor the next.
    with services.database.transaction():
        new_token = make_sync_token(request, calendar_id)
        if old_token:
            changes = services.dav_objects.list_changes_since(
                user_id, calendar_id, old_token.removeprefix(TOKEN_START))
            if changes is None:
                raise DavProblem(403, DAV + "valid-sync-token")
            dav_objects = changes.objects
            gone_names = changes.gone_names
        else:
            dav_objects = services.dav_objects.list(user_id, calendar_id)
            gone_names = []
        responses = _describe_objects(request, calendar_id, dav_objects, report)
    for name in gone_names:
        responses.append(write_gone(object_path(calendar_id, name)))
    return answer_multistatus(responses, new_token)


def _describe_objects(request, calendar_id, dav_objects, report):
    """Returns the response elements about some events, with what the report asks."""
    asked_tags = list_asked_properties(report)
    contents = {}
    if asked_tags is not None and CALENDAR_DATA in asked_tags:
        contents = request.services.dav_objects.read(request.person.id, calendar_id, dav_objects)
    responses = []
    for dav_object in dav_objects:
        properties = describe_object(dav_object, contents.get(dav_object.event_id))
        responses.append(write_properties(object_path(calendar_id, dav_object.name), properties, asked_tags))
    return responses
