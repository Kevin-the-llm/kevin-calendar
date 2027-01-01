"""Tests for taking calendars out, and bringing them in again."""

import io
import unittest
import uuid
import zipfile

from import_for_tests import ImportTestCase, read_example

# What another copy of the same event may have of its own.
OWN_FIELDS = ("id", "event_id", "calendar_id", "series_id", "revision")


class ExportTest(ImportTestCase):
    def list_all(self, calendar_id):
        """Returns all that the calls say about the events of a calendar, without
        what is different in a copy."""
        found = []
        for instance in self.list_instances(first_day="2027-01-01", day_after="2028-01-01", calendar_id=calendar_id):
            event = self.call_ok("GET", f"/v1/events/{instance['event_id']}", schema="Event")
            for name in OWN_FIELDS:
                instance.pop(name, None)
                event.pop(name, None)
            found.append((instance, event))
        return found

    def assert_copy_is_the_same(self):
        """Takes the calendar out and brings it into a new one."""
        copy_id = self.make_calendar()
        self.import_file(self.export(), copy_id)
        events = self.list_all(self.calendar_id)
        self.assertTrue(events)
        self.assertEqual(self.list_all(copy_id), events)
        return copy_id

    def test_files_of_other_apps_come_out_as_they_went_in(self):
        for name in ("google.ics", "outlook.ics", "apple.ics", "thunderbird.ics"):
            with self.subTest(file=name):
                self.import_file(read_example(name))
        self.assert_copy_is_the_same()

    def test_events_made_here_come_back_the_same(self):
        self.make_event(
            str(uuid.uuid4()), title="C:\\New; plan, \"quoted\"", description="Two\nlines \\n é 日本",
            start="2027-05-03T10:00", end="2027-05-03T11:00", colour="rust", busy=False,
            visibility="public", reminders=[])
        self.make_event(
            str(uuid.uuid4()), title="In UTC", start="2027-05-03T10:00", end="2027-05-03T18:00",
            time_zone="UTC", end_time_zone="Asia/Kolkata", reminders=[5, 60])
        self.make_event(
            str(uuid.uuid4()), title="Late", start="2027-05-03T23:00", end="2027-05-04T01:00",
            time_zone="America/Los_Angeles", rrule="FREQ=DAILY;UNTIL=20270506")
        self.make_event(
            str(uuid.uuid4()), title="Yoga", all_day=True, start="2027-05-03", end="2027-05-04", time_zone=None,
            rrule="FREQ=MONTHLY;BYDAY=1MO;UNTIL=20270801")
        self.make_event(
            str(uuid.uuid4()), title="Mia's birthday", kind="birthday", birth_year=1990, all_day=True,
            start="1990-03-14", end="1990-03-15", time_zone=None, rrule="FREQ=YEARLY")
        self.make_event(
            str(uuid.uuid4()), title="Mixed", start="2027-05-04T10:00", end="2027-05-04T11:00", colour="#C2185B")
        self.assert_copy_is_the_same()

    def test_a_mixed_colour_has_the_nearest_word_for_other_apps(self):
        self.call_ok("PUT", f"/v1/calendars/{self.calendar_id}/mine", {"colour": "#FF0000"}, schema="Calendar")
        self.make_event(title="Mixed", start="2027-05-04T10:00", end="2027-05-04T11:00", colour="#2F6F45")
        lines = self.export().decode().splitlines()
        self.assertEqual(
            [line for line in lines if "COLO" in line],
            ["COLOR:red", "X-KEVIN-COLOUR:#FF0000", "COLOR:green", "X-KEVIN-COLOUR:#2F6F45"])
        self.assertEqual(self.look_inside(self.export())[0]["colour"], "#FF0000")

    def test_changed_and_deleted_days_come_back_the_same(self):
        event_id = str(uuid.uuid4())
        self.make_event(
            event_id, title="Sync", start="2027-01-04T09:00", end="2027-01-04T10:00", rrule="FREQ=WEEKLY;COUNT=5")
        path = f"/v1/events/{event_id}?scope=this&at="
        changed = self.call_ok(
            "PATCH", path + "2027-01-11T09:00",
            {"base_revision": 1, "title": "Moved", "start": "2027-01-12T09:00", "end": "2027-01-12T10:00"},
            schema="Event")
        self.assertEqual(changed["title"], "Moved")
        self.call_ok("DELETE", path + "2027-01-18T09:00", schema="Done")
        gone = self.call_ok(
            "PATCH", path + "2027-01-25T09:00", {"base_revision": 1, "title": "Gone"}, schema="Event")
        self.call_ok("DELETE", f"/v1/events/{gone['id']}", schema="Done")
        copy_id = self.assert_copy_is_the_same()
        self.assertEqual(len(self.list_all(copy_id)), 3)

    def test_an_export_comes_into_its_own_calendar_without_a_change(self):
        self.make_event(title="Lunch", start="2027-05-03T10:00", end="2027-05-03T11:00")
        report = self.import_file(self.export())
        self.assertEqual((report["added"], report["updated"], report["unchanged"]), (0, 0, 1))

    def test_what_the_app_does_not_know_is_written_back(self):
        self.import_file(read_example("google.ics"))
        exported = self.export().replace(b"\r\n ", b"").decode()
        self.assertIn("UID:lunch@google.com", exported)
        self.assertIn("PARTSTAT=ACCEPTED;CN=Sam;X-NUM-GUESTS=0:mailto:sam@example.com", exported)
        self.assertIn("BEGIN:VTIMEZONE\r\nTZID:Europe/Paris", exported)
        self.assertEqual(exported.count("X-GOOGLE-CONFERENCE"), 1)

    def test_all_calendars_come_as_a_zip(self):
        self.make_calendar("A/B: test")
        headers, content = self.download("/v1/export.zip")
        self.assertEqual(headers["Content-Type"], "application/zip")
        self.assertIn("Kevin%20calendars.zip", headers["Content-Disposition"])
        with zipfile.ZipFile(io.BytesIO(content)) as archive:
            names = sorted(name.rpartition("_")[0].rpartition("_")[0] for name in archive.namelist())
            self.assertEqual(names, ["A_B_ test", "Personal"])

    def test_nobody_gets_the_calendar_of_someone_else(self):
        status, _answer = self.service.call(
            "GET", f"/v1/calendars/{self.calendar_id}/export.ics", token="sam")
        self.assertEqual(status, 404)


if __name__ == "__main__":
    unittest.main()
