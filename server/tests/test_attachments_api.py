"""Tests for the files at events, through the calls."""

import base64
import http.client
import time
import unittest

from service_for_tests import SAM, run_housekeeping
from test_calendar_api import LUNCH_ID, TRIP_ID, CalendarApiTestCase

LUNCH_PATH = f"/v1/events/{LUNCH_ID}"
TICKET = b"%PDF made-up ticket"
DAY_IN_SECONDS = 24 * 60 * 60


class AttachmentsTestCase(CalendarApiTestCase):
    def upload(self, content=TICKET, name="Ticket.pdf", token="alex"):
        """Uploads a file. Returns it as an attachment."""
        body = {"file": base64.b64encode(content).decode()}
        answer = self.call_ok("POST", "/v1/files", body, schema="UploadedFile", token=token)
        return {"id": answer["id"], "name": name, "size": answer["size"]}

    def download(self, file_id, token="alex"):
        """Returns (status, type, bytes) of a file."""
        connection = http.client.HTTPConnection("127.0.0.1", self.service.server.server_port, timeout=10)
        try:
            connection.request("GET", f"/v1/files/{file_id}", headers={"Authorization": f"Bearer {token}"})
            response = connection.getresponse()
            return response.status, response.getheader("Content-Type"), response.read()
        finally:
            connection.close()

    def share(self, role):
        self.call_ok("GET", "/v1/me", token="sam")
        path = f"/v1/calendars/{self.calendar_id}/shares"
        self.call_ok("PUT", path, {"user_id": SAM.id, "role": role})

    def count_files(self):
        return self.service.database.row("SELECT COUNT(*) AS files FROM files")["files"]

    def age_files(self):
        """Makes every file two days old, and lets the service tidy up."""
        self.service.database.execute(
            "UPDATE files SET uploaded_at = ?", (int(time.time()) - 2 * DAY_IN_SECONDS,))
        run_housekeeping(self.service)


class AttachTest(AttachmentsTestCase):
    def test_an_event_keeps_its_files(self):
        ticket = self.upload()
        event = self.make_event(attachments=[ticket])
        self.assertEqual(event["attachments"], [ticket])
        self.assertEqual(self.call_ok("GET", LUNCH_PATH, schema="Event")["attachments"], [ticket])
        self.assertEqual(self.download(ticket["id"]), (200, "application/octet-stream", TICKET))

    def test_an_event_has_none_at_first(self):
        self.assertEqual(self.make_event()["attachments"], [])

    def test_another_change_leaves_them_alone(self):
        ticket = self.upload()
        self.make_event(attachments=[ticket])
        event = self.call_ok("PATCH", LUNCH_PATH, {"base_revision": 1, "title": "Dinner"})
        self.assertEqual(event["attachments"], [ticket])
        self.assertEqual(event["revision"], 2)

    def test_two_changes_to_them_do_not_undo_each_other(self):
        self.make_event()
        self.call_ok("PATCH", LUNCH_PATH, {"base_revision": 1, "attachments": [self.upload()]})
        self.assert_refused(409, "PATCH", LUNCH_PATH, {"base_revision": 1, "attachments": [self.upload()]})

    def test_the_rest_of_a_series_keeps_them(self):
        ticket = self.upload()
        self.make_event(attachments=[ticket], rrule="FREQ=DAILY;COUNT=4")
        later = self.call_ok(
            "PATCH", LUNCH_PATH + "?scope=following&at=2026-12-28T12:30", {"base_revision": 1, "title": "Late"})
        self.assertNotEqual(later["id"], LUNCH_ID)
        self.assertEqual(later["attachments"], [ticket])

    def test_wrong_ones_are_refused(self):
        ticket = self.upload()
        for attachments in [None, ["f_1"], [{"id": ticket["id"]}], [{**ticket, "name": ""}], [ticket] * 21]:
            with self.subTest(attachments=attachments):
                self.assert_refused(400, "POST", "/v1/events", {
                    "id": TRIP_ID, "calendar_id": self.calendar_id, "all_day": True,
                    "start": "2026-12-27", "end": "2026-12-28", "attachments": attachments})

    def test_a_late_change_is_saved_without_a_file_that_is_gone(self):
        ticket = self.upload()
        kept = self.upload()
        self.make_event(attachments=[kept])
        self.age_files()
        event = self.call_ok("PATCH", LUNCH_PATH, {
            "base_revision": 1, "title": "Brunch", "attachments": [kept, ticket]}, schema="Event")
        self.assertEqual((event["title"], event["attachments"]), ("Brunch", [kept]))

    def test_a_late_new_event_is_saved_without_a_file_that_is_gone(self):
        ticket = self.upload()
        self.age_files()
        self.assertEqual(self.make_event(attachments=[ticket])["attachments"], [])

    def test_importing_the_event_again_keeps_them(self):
        ticket = self.upload()
        self.make_event(attachments=[ticket])
        lines = ["BEGIN:VCALENDAR", "BEGIN:VEVENT", f"UID:{LUNCH_ID}", "SUMMARY:Brunch",
                 "DTSTART:20261226T113000Z", "DTEND:20261226T133000Z", "END:VEVENT", "END:VCALENDAR"]
        self.call_ok("POST", "/v1/import", {
            "file": base64.b64encode("\r\n".join(lines).encode()).decode(), "file_name": "a.ics",
            "targets": [{"index": 0, "calendar_id": self.calendar_id}]})
        event = self.call_ok("GET", LUNCH_PATH)
        self.assertEqual((event["title"], event["attachments"]), ("Brunch", [ticket]))


class WhoMayReadTest(AttachmentsTestCase):
    def setUp(self):
        super().setUp()
        self.ticket = self.upload()
        self.make_event(attachments=[self.ticket])

    def test_only_who_sees_the_details(self):
        self.assertEqual(self.download(self.ticket["id"], token="sam")[0], 404)
        for role, status in [("freebusy", 404), ("read", 200), ("write", 200)]:
            with self.subTest(role=role):
                self.share(role)
                self.assertEqual(self.download(self.ticket["id"], token="sam")[0], status)

    def test_a_private_event_hides_them(self):
        self.share("read")
        self.call_ok("PATCH", LUNCH_PATH, {"base_revision": 1, "visibility": "private"})
        self.assertEqual(self.call_ok("GET", LUNCH_PATH, schema="Event", token="sam")["attachments"], [])
        self.assertEqual(self.download(self.ticket["id"], token="sam")[0], 404)

    def test_nobody_gets_a_file_by_attaching_it(self):
        own_calendar_id = self.list_calendars(token="sam")[0]["id"]
        self.assert_refused(400, "POST", "/v1/events", {
            "id": TRIP_ID, "calendar_id": own_calendar_id, "all_day": True, "start": "2026-12-27",
            "end": "2026-12-28", "attachments": [self.ticket]}, token="sam")
        self.assertEqual(self.download(self.ticket["id"], token="sam")[0], 404)


class SpaceTest(AttachmentsTestCase):
    def test_a_file_without_an_event_leaves_after_a_day(self):
        self.upload()
        run_housekeeping(self.service)
        self.assertEqual(self.count_files(), 1)
        self.age_files()
        self.assertEqual(self.count_files(), 0)

    def test_a_deleted_event_keeps_its_file_until_it_is_gone_for_good(self):
        ticket = self.upload()
        self.make_event(attachments=[ticket])
        self.call_ok("DELETE", LUNCH_PATH)
        self.age_files()
        self.call_ok("POST", LUNCH_PATH + "/restore")
        self.assertEqual(self.download(ticket["id"])[2], TICKET)
        self.service.services.events.remove(LUNCH_ID)
        self.age_files()
        self.assertEqual(self.count_files(), 0)

    def test_there_is_only_so_much_room(self):
        self.upload()
        self.service.database.execute("UPDATE files SET size = ?", (200 * 1024 * 1024,))
        self.assert_refused(413, "POST", "/v1/files", {"file": base64.b64encode(TICKET).decode()})
        self.upload(token="sam")

    def test_a_file_is_sealed_in_the_store(self):
        self.upload()
        self.assertNotIn(TICKET, self.service.database.row("SELECT data FROM files")["data"])


if __name__ == "__main__":
    unittest.main()
