"""Another calendar app for the tests: it speaks CalDAV with an app password."""

import base64
import http.client
import xml.etree.ElementTree as ElementTree

from test_calendar_api import CalendarApiTestCase

NAMESPACES = {
    "d": "DAV:",
    "cal": "urn:ietf:params:xml:ns:caldav",
    "cs": "http://calendarserver.org/ns/",
    "ic": "http://apple.com/ns/ical/",
}
NAMESPACE_WORDS = " ".join(f'xmlns:{name}="{address}"' for name, address in NAMESPACES.items())

DINNER = """
UID:dinner@example.com
DTSTART;TZID=Europe/Paris:20270105T190000
DTEND;TZID=Europe/Paris:20270105T210000
SUMMARY:Dinner
"""

CLUB = """
UID:club@example.com
DTSTART;TZID=Europe/Paris:20270104T180000
DTEND;TZID=Europe/Paris:20270104T190000
RRULE:FREQ=WEEKLY;COUNT=4
SUMMARY:Club
"""

CLUB_LATER = """
UID:club@example.com
RECURRENCE-ID;TZID=Europe/Paris:20270111T180000
DTSTART;TZID=Europe/Paris:20270111T200000
DTEND;TZID=Europe/Paris:20270111T210000
SUMMARY:Club, later
"""


def make_object(*events):
    """Returns the file of one event. Each text has the lines of a VEVENT."""
    lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Example//EN"]
    for event in events:
        lines += ["BEGIN:VEVENT", "DTSTAMP:20270101T000000Z", *event.strip().splitlines(), "END:VEVENT"]
    return "\r\n".join([*lines, "END:VCALENDAR", ""]).encode()


def make_xml(tag, content):
    """Returns the body of a request."""
    return f'<?xml version="1.0"?><{tag} {NAMESPACE_WORDS}>{content}</{tag}>'.encode()


class DavAnswerForTests:
    """What a CalDAV call answered."""

    def __init__(self, response):
        self.status = response.status
        self.headers = response.headers
        self.content = response.read()

    def xml(self):
        """Returns the root element of the answer."""
        return ElementTree.fromstring(self.content)

    def by_path(self):
        """Returns {address: response element}."""
        found = {}
        for element in self.xml().findall("d:response", NAMESPACES):
            found[element.findtext("d:href", namespaces=NAMESPACES)] = element
        return found

    def sync_token(self):
        """Returns the token for the next sync."""
        return self.xml().findtext("d:sync-token", namespaces=NAMESPACES)


class DavTestCase(CalendarApiTestCase):
    """Calls the CalDAV addresses as Alex, and the app's calls too."""

    def setUp(self):
        super().setUp()
        self.passwords = {"alex": self.make_password("alex")}
        self.folder = f"/dav/calendars/{self.calendar_id}/"

    def make_password(self, token):
        """Makes an app password. Returns the words behind "Basic"."""
        answer = self.call_ok(
            "POST", "/v1/app-passwords", {"name": "Phone"}, schema="NewAppPassword", token=token)
        return base64.b64encode(f"{token}@example.com:{answer['password']}".encode()).decode()

    def dav(self, method, path, content=None, token="alex", **headers):
        """Makes one call. A header like if_match is If-Match."""
        all_headers = {name.replace("_", "-"): value for name, value in headers.items()}
        if token is not None:
            all_headers["Authorization"] = "Basic " + self.passwords[token]
        connection = http.client.HTTPConnection("127.0.0.1", self.service.server.server_port, timeout=10)
        self.addCleanup(connection.close)
        connection.request(method, path, content, all_headers)
        return DavAnswerForTests(connection.getresponse())

    def put(self, name, *events, status=201, **headers):
        """Sends an event, which must be answered with this status."""
        answer = self.dav("PUT", self.folder + name, make_object(*events), **headers)
        self.assertEqual(answer.status, status, answer.content)
        return answer

    def read(self, name, **options):
        """Returns (the file of an event, its ETag)."""
        answer = self.dav("GET", self.folder + name, **options)
        self.assertEqual(answer.status, 200, answer.content)
        return answer.content.decode(), answer.headers["ETag"]

    def sync(self, token="", person="alex"):
        """Returns ({address: status}, next token) of what changed since a token."""
        body = make_xml("d:sync-collection", (
            f"<d:sync-token>{token}</d:sync-token><d:sync-level>1</d:sync-level>"
            "<d:prop><d:getetag/></d:prop>"))
        answer = self.dav("REPORT", self.folder, body, token=person)
        self.assertEqual(answer.status, 207, answer.content)
        changes = {}
        for path, element in answer.by_path().items():
            is_gone = element.findtext("d:status", namespaces=NAMESPACES) is not None
            changes[path.removeprefix(self.folder)] = "gone" if is_gone else "changed"
        return changes, answer.sync_token()

    def share_with_sam(self, role):
        """Lets Sam in, with an app password."""
        self.call_ok("GET", "/v1/me", token="sam")
        self.passwords["sam"] = self.make_password("sam")
        self.call_ok(
            "PUT", f"/v1/calendars/{self.calendar_id}/shares", {"user_id": "u_sam@example.com", "role": role})
