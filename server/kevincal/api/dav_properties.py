"""What another calendar app can ask about a person, their calendars and events.

Each describe function returns the element of every property, by its tag."""

import urllib.parse

from ..access import ROLES_THAT_WRITE
from ..ical.colours import APP_COLOURS
from .dav_xml import APPLE, CALDAV, CALENDAR_SERVER, DAV, make_element, make_href

ROOT_PATH = "/dav/"
PRINCIPAL_PATH = "/dav/principal/"
HOME_PATH = "/dav/calendars/"

OBJECT_TYPE = "text/calendar; charset=utf-8; component=VEVENT"

# nginx takes as much when it isn't told otherwise.
MOST_OBJECT_BYTES = 1024 * 1024

# A sync token has to look like an address.
TOKEN_START = "urn:kevincal:sync:"

CALENDAR_REPORTS = (CALDAV + "calendar-multiget", CALDAV + "calendar-query", DAV + "sync-collection")


def calendar_path(calendar_id):
    """Returns the address of a calendar."""
    return f"{HOME_PATH}{urllib.parse.quote(calendar_id, safe='')}/"


def object_path(calendar_id, name):
    """Returns the address of an event."""
    return calendar_path(calendar_id) + urllib.parse.quote(name, safe="@")


def describe_person(person, is_principal):
    """Describes the page that an app starts at, or the one about the person."""
    resource_types = [make_element(DAV + "collection")]
    if is_principal:
        resource_types.append(make_element(DAV + "principal"))
    address = person.id.removeprefix("u_")
    return _by_tag([
        make_element(DAV + "resourcetype", children=resource_types),
        make_element(DAV + "displayname", person.name),
        *_describe_owner(),
        make_element(DAV + "principal-URL", children=[make_href(PRINCIPAL_PATH)]),
        make_element(CALDAV + "calendar-home-set", children=[make_href(HOME_PATH)]),
        make_element(CALDAV + "calendar-user-address-set", children=[
            make_href(f"mailto:{address}"), make_href(PRINCIPAL_PATH)]),
    ])


def describe_home():
    """Describes the folder that has the person's calendars."""
    return _by_tag([
        make_element(DAV + "resourcetype", children=[make_element(DAV + "collection")]),
        make_element(DAV + "displayname", "Kevin Calendar"),
        *_describe_owner(),
        _write_privileges(["read", "read-current-user-privilege-set"]),
    ])


def describe_calendar(calendar, sync_token):
    """Describes a Calendar as the person sees it."""
    privileges = ["read", "read-current-user-privilege-set"]
    if calendar.kind != "subscription" and calendar.role in ROLES_THAT_WRITE:
        privileges += ["write", "write-content", "bind", "unbind"]
    reports = []
    for tag in CALENDAR_REPORTS:
        report = make_element(DAV + "report", children=[make_element(tag)])
        reports.append(make_element(DAV + "supported-report", children=[report]))
    event_component = make_element(CALDAV + "comp")
    event_component.set("name", "VEVENT")
    data_type = make_element(CALDAV + "calendar-data")
    data_type.set("content-type", "text/calendar")
    data_type.set("version", "2.0")
    return _by_tag([
        make_element(DAV + "resourcetype", children=[
            make_element(DAV + "collection"), make_element(CALDAV + "calendar")]),
        make_element(DAV + "displayname", calendar.name),
        make_element(CALDAV + "calendar-description", calendar.description),
        # The last two digits say that nothing shines through.
        make_element(APPLE + "calendar-color", f"#{APP_COLOURS[calendar.colour]}FF"),
        make_element(APPLE + "calendar-order", str(calendar.position)),
        make_element(CALDAV + "supported-calendar-component-set", children=[event_component]),
        make_element(CALDAV + "supported-calendar-data", children=[data_type]),
        make_element(CALDAV + "max-resource-size", str(MOST_OBJECT_BYTES)),
        make_element(DAV + "supported-report-set", children=reports),
        make_element(DAV + "sync-token", sync_token),
        make_element(CALENDAR_SERVER + "getctag", sync_token),
        *_describe_owner(),
        _write_privileges(privileges),
    ])


def describe_object(dav_object, content=None):
    """Describes an event. content is its file, for an app that asked for it."""
    properties = [
        make_element(DAV + "resourcetype"),
        make_element(DAV + "getetag", write_etag(dav_object)),
        make_element(DAV + "getcontenttype", OBJECT_TYPE),
        *_describe_owner(),
    ]
    if content is not None:
        properties.append(make_element(CALDAV + "calendar-data", content.decode()))
    return _by_tag(properties)


def write_etag(dav_object):
    """Returns an event's tag like HTTP writes it."""
    return f'"{dav_object.tag}"'


def _describe_owner():
    """Returns the properties that everything has. An app only gets to see the
    pages of its own person."""
    return [
        make_element(DAV + "current-user-principal", children=[make_href(PRINCIPAL_PATH)]),
        make_element(DAV + "owner", children=[make_href(PRINCIPAL_PATH)]),
    ]


def _write_privileges(names):
    """Returns the element that says what the person may do."""
    privileges = []
    for name in names:
        privileges.append(make_element(DAV + "privilege", children=[make_element(DAV + name)]))
    return make_element(DAV + "current-user-privilege-set", children=privileges)


def _by_tag(elements):
    """Returns the elements by their tags."""
    return {element.tag: element for element in elements}
