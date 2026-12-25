"""What the tests of import and export share."""

import base64
import http.client
from pathlib import Path

from test_calendar_api import CalendarApiTestCase

FILES = Path(__file__).parent / "files"


def read_example(name):
    """Returns the bytes of a file like another calendar app writes it."""
    return (FILES / name).read_bytes()


def make_file(*events, head=""):
    """Returns the bytes of a file. Each event is its lines."""
    lines = ["BEGIN:VCALENDAR", *head.splitlines()]
    for event in events:
        lines += ["BEGIN:VEVENT", *event.strip().splitlines(), "END:VEVENT"]
    lines += ["END:VCALENDAR", ""]
    return "\r\n".join(lines).encode()


class ImportTestCase(CalendarApiTestCase):
    """Sends files through the calls."""

    def look_inside(self, content, file_name="file.ics"):
        body = {"file": base64.b64encode(content).decode(), "file_name": file_name}
        answer = self.call_ok("POST", "/v1/import?dry_run=1", body, schema="ImportPreview")
        return answer["calendars"]

    def import_file(self, content, calendar_id=None, index=0, **fields):
        body = {
            "file": base64.b64encode(content).decode(),
            "targets": [{"index": index, "calendar_id": calendar_id or self.calendar_id}],
            **fields,
        }
        return self.call_ok("POST", "/v1/import", body, schema="ImportReport")

    def make_calendar(self, name="Copy", **fields):
        body = {"name": name, "colour": "teal", **fields}
        return self.call_ok("POST", "/v1/calendars", body, schema="Calendar")["id"]

    def list_instances(self, first_day="2027-01-01", day_after="2028-01-01", calendar_id=None):
        """Returns the instances of a calendar."""
        path = f"/v1/instances?from={first_day}&to={day_after}"
        instances = self.call_ok("GET", path, schema="InstanceList")["instances"]
        return [it for it in instances if it["calendar_id"] == (calendar_id or self.calendar_id)]

    def list_starts(self, title, **range_of_days):
        """Returns when an event with this title starts."""
        return [it["start"] for it in self.list_instances(**range_of_days) if it["title"] == title]

    def get_by_title(self, title, calendar_id=None):
        """Returns the first event with this title in full."""
        for instance in self.list_instances(calendar_id=calendar_id):
            if instance["title"] == title:
                return self.call_ok("GET", f"/v1/events/{instance['event_id']}", schema="Event")
        self.fail(f"There is no {title}")

    def download(self, path):
        """Returns (headers, bytes) of a call that answers with a file."""
        connection = http.client.HTTPConnection("127.0.0.1", self.service.server.server_port, timeout=10)
        self.addCleanup(connection.close)
        connection.request("GET", path, headers={"Authorization": "Bearer alex"})
        response = connection.getresponse()
        self.assertEqual(response.status, 200)
        return response.headers, response.read()

    def export(self, calendar_id=None):
        """Returns the bytes of a calendar's file."""
        return self.download(f"/v1/calendars/{calendar_id or self.calendar_id}/export.ics")[1]
