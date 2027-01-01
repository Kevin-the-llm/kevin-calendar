"""Tests for bringing in files of other calendar apps, through the calls."""

import base64
import io
import unittest
import zipfile

from import_for_tests import ImportTestCase, make_file, read_example
from kevincal.store import importer

NOON = "UID:noon\nDTSTART;TZID=Europe/Paris:20270120T120000\nDTEND;TZID=Europe/Paris:20270120T130000\n"


class GoogleImportTest(ImportTestCase):
    def setUp(self):
        super().setUp()
        self.content = read_example("google.ics")

    def test_a_look_inside_changes_nothing(self):
        [calendar] = self.look_inside(self.content)
        self.assertEqual(calendar, {
            "name": "Alex's work", "description": "Meetings, mostly", "time_zone": "Europe/Paris",
            "colour": None, "event_count": 3})
        self.assertEqual(self.list_instances(), [])

    def test_a_single_event_keeps_its_details(self):
        report = self.import_file(self.content)
        self.assertEqual((report["added"], report["done"], report["total"]), (3, 3, 3))
        self.assertEqual(report["notes"], [])
        event = self.get_by_title("Lunch with Sam")
        self.assertEqual(event["start"], "2027-01-15T14:00")
        self.assertEqual(event["time_zone"], "Europe/Paris")
        self.assertEqual(event["location"], "12 Rue Cler, Paris")
        self.assertEqual(event["reminders"], [10, 1440])
        self.assertEqual(
            event["description"],
            "Bring the **plans**\N{NO-BREAK SPACE}please.\nSee [the plans](https://example.com/plans)")
        self.assertEqual(event["video_link"], "https://meet.google.com/abc-defg-hij")

    def test_a_series_keeps_its_deleted_and_changed_days(self):
        self.import_file(self.content)
        self.assertEqual(self.list_starts("Sync"), [
            "2027-01-04T08:00:00Z", "2027-01-25T08:00:00Z", "2027-02-01T08:00:00Z", "2027-02-08T08:00:00Z"])
        self.assertEqual(self.list_starts("Sync (later)"), ["2027-01-18T13:00:00Z"])

    def test_an_all_day_event_keeps_its_days(self):
        self.import_file(self.content)
        event = self.get_by_title("Away")
        self.assertEqual((event["start"], event["end"], event["all_day"]), ("2027-03-01", "2027-03-04", True))
        self.assertEqual((event["busy"], event["visibility"]), (False, "private"))
        self.assertIsNone(event["reminders"])

    def test_the_same_file_again_changes_nothing(self):
        self.import_file(self.content)
        event = self.get_by_title("Lunch with Sam")
        self.call_ok(
            "PATCH", f"/v1/events/{event['id']}", {"base_revision": 1, "title": "Dinner"}, schema="Event")
        exported_later = self.content.replace(b"DTSTAMP:20261225", b"DTSTAMP:20270101")
        report = self.import_file(exported_later)
        self.assertEqual((report["added"], report["updated"], report["unchanged"]), (0, 0, 3))
        self.get_by_title("Dinner")

    def test_a_newer_file_updates_what_changed(self):
        self.import_file(self.content)
        report = self.import_file(self.content.replace(b"Sync (later)", b"Sync (even later)"))
        self.assertEqual((report["added"], report["updated"], report["unchanged"]), (0, 1, 2))
        self.assertEqual(len(self.list_starts("Sync (even later)")), 1)
        self.assertEqual(self.list_starts("Sync (later)"), [])

    def test_what_the_person_deleted_stays_deleted(self):
        self.import_file(self.content)
        event = self.get_by_title("Away")
        self.call_ok("DELETE", f"/v1/events/{event['id']}", schema="Done")
        report = self.import_file(self.content)
        self.assertEqual(report["skipped"], 1)
        self.assertEqual(report["notes"], [{
            "title": "Away", "day": "2027-03-01", "skipped": True,
            "text": "It was deleted from this calendar."}])

    def test_the_words_are_found_and_not_readable_in_the_store(self):
        self.import_file(self.content)
        found = self.call_ok("GET", "/v1/search?q=sam", schema="SearchResults")
        self.assertEqual([it["title"] for it in found["upcoming"]], ["Lunch with Sam"])
        dump = b"".join(bytes(row["data"]) for row in self.service.database.rows("SELECT data FROM event_origins"))
        self.assertNotIn(b"sam@example.com", dump)


class OtherAppsImportTest(ImportTestCase):
    def test_outlooks_own_zone_names_are_known(self):
        report = self.import_file(read_example("outlook.ics"))
        self.assertEqual((report["added"], report["notes"]), (2, []))
        self.assertEqual(self.list_starts("Review"), ["2027-02-02T09:00:00Z"])
        self.assertEqual(self.list_starts("Call New York"), ["2027-02-03T15:00:00Z"])
        self.assertEqual(self.get_by_title("Review")["reminders"], [15])

    def test_a_file_of_apple_calendar(self):
        content = read_example("apple.ics")
        self.assertEqual(self.look_inside(content)[0]["colour"], "blue")
        self.import_file(content)
        flight = self.get_by_title("Flight to New York")
        self.assertEqual((flight["time_zone"], flight["end_time_zone"]), ("Europe/Paris", "America/New_York"))
        self.assertEqual((flight["end"], flight["reminders"]), ("2027-02-10T12:30", [60]))
        self.assertEqual(self.list_starts("Market"), ["2027-04-05", "2027-04-12", "2027-05-01"])
        self.assertEqual(self.get_by_title("Market")["reminders"], [-540])

    def test_a_file_of_thunderbird(self):
        content = read_example("thunderbird.ics")
        self.assertEqual(self.look_inside(content, "Alex/choir.ics")[0]["name"], "choir")
        report = self.import_file(content)
        self.assertEqual((report["added"], report["skipped"]), (3, 1))
        self.assertEqual(self.list_starts("Choir", day_after="2027-03-01"), [
            "2027-01-05T18:00:00Z", "2027-02-02T18:00:00Z"])
        self.assertEqual(self.get_by_title("Choir")["colour"], "green")
        self.assertEqual(self.list_starts("Run, wherever I am"), ["2027-01-06T07:00:00Z"])
        self.assertEqual(len(self.list_starts("Beep")), 1)
        self.assertEqual([note["text"] for note in report["notes"]], [
            "Its repeat rule is too unusual, so only the first one is there.", "It has no start."])


class OddFilesTest(ImportTestCase):
    def test_a_zip_has_a_calendar_for_each_file(self):
        packed = io.BytesIO()
        with zipfile.ZipFile(packed, "w") as archive:
            archive.writestr("work.ics", read_example("google.ics"))
            archive.writestr("notes.txt", "not a calendar")
            archive.writestr("family.ics", read_example("apple.ics"))
        names = [calendar["name"] for calendar in self.look_inside(packed.getvalue())]
        self.assertEqual(names, ["Alex's work", "Family"])
        report = self.import_file(packed.getvalue(), index=1)
        self.assertEqual(report["added"], 2)

    def test_other_files_are_refused(self):
        for content in (b"hello", b"", b"PK\x03\x04 broken"):
            with self.subTest(content=content):
                answer = self.assert_refused_file(content)
                self.assertIn("file", answer["error"])

    def test_a_file_may_be_10_mb(self):
        content = make_file(NOON + "SUMMARY:Noon")
        for size, expected_status in ((3_000_000, 200), (10 * 1024 * 1024 + 1, 413)):
            with self.subTest(size=size):
                body = {"file": base64.b64encode(content.ljust(size, b"\n")).decode()}
                status, _ = self.service.call(
                    "POST", "/v1/import?dry_run=1", body, headers={"Idempotency-Key": "k"})
                self.assertEqual(status, expected_status)

    def assert_refused_file(self, content):
        body = {"file": base64.b64encode(content).decode()}
        status, answer = self.service.call("POST", "/v1/import?dry_run=1", body)
        self.assertEqual(status, 400)
        return answer

    def test_a_calendar_of_someone_else_is_not_a_target(self):
        calendars = self.service.call("GET", "/v1/calendars", token="sam")[1]["calendars"]
        body = {"file": "QkVHSU46VkNBTEVOREFSDQpFTkQ6VkNBTEVOREFSDQo=",
                "targets": [{"index": 0, "calendar_id": calendars[0]["id"]}]}
        self.assertEqual(self.service.call("POST", "/v1/import", body)[0], 404)

    def test_a_broken_event_does_not_spoil_the_others(self):
        content = make_file(NOON + "SUMMARY:Noon").replace(
            b"BEGIN:VCALENDAR", b"BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nBEGIN:VALARM\r\nnonsense", 1)
        self.assertEqual(self.import_file(content)["added"], 1)
        self.assertEqual(len(self.list_starts("Noon")), 1)

    def test_rules_that_never_end_or_never_happen_do_no_harm(self):
        for number, rule in enumerate([
                "FREQ=DAILY;INTERVAL=0", "FREQ=MINUTELY;BYMONTH=2;BYMONTHDAY=30", "FREQ=DAILY;COUNT=0",
                "FREQ=YEARLY;BYMONTH=2;BYMONTHDAY=30;BYEASTER=1", "FREQ=WEEKLY;BYDAY=XX", "nonsense"]):
            with self.subTest(rule=rule):
                event = NOON.replace("noon", f"rule{number}") + f"SUMMARY:Rule {number}\nRRULE:{rule}"
                self.assertEqual(self.import_file(make_file(event))["added"], 1)
                self.assertEqual(len(self.list_starts(f"Rule {number}")), 1)

    def test_a_rule_by_the_hour_stops_after_5000(self):
        report = self.import_file(make_file(NOON + "SUMMARY:Pill\nRRULE:FREQ=HOURLY;INTERVAL=8"))
        self.assertEqual(
            [note["text"] for note in report["notes"]],
            ["It happens very often, so only the first 5000 times are there."])
        self.assertEqual(len(self.list_starts("Pill", first_day="2027-02-01", day_after="2027-02-02")), 3)
        row = self.service.database.row("SELECT COUNT(*) AS number FROM instances")
        self.assertLessEqual(row["number"], 5000)

    def test_a_rule_by_the_hour_can_be_changed_from_the_middle_of_a_day(self):
        self.import_file(make_file(NOON + "SUMMARY:Pill\nRRULE:FREQ=HOURLY;INTERVAL=3"))
        event = self.get_by_title("Pill")
        path = f"/v1/events/{event['id']}?scope=following&at=2027-01-21T12:00"
        self.call_ok("PATCH", path, {"base_revision": 1, "title": "Drops"}, schema="Event")
        day = {"first_day": "2027-01-21", "day_after": "2027-01-22"}
        self.assertEqual(self.list_starts("Pill", **day)[-1], "2027-01-21T08:00:00Z")
        self.assertEqual(self.list_starts("Drops", **day)[0], "2027-01-21T11:00:00Z")

    def test_a_large_file_takes_several_calls(self):
        seconds = importer.SECONDS_PER_CALL
        self.addCleanup(setattr, importer, "SECONDS_PER_CALL", seconds)
        importer.SECONDS_PER_CALL = 0
        content = read_example("google.ics")
        done = 0
        for expected in (1, 2, 3):
            report = self.import_file(content, start_at=done)
            done = report["done"]
            self.assertEqual((done, report["added"], report["total"]), (expected, 1, 3))

    def test_a_changed_day_that_the_rule_does_not_give_is_there_too(self):
        series = NOON + "SUMMARY:Class\nRRULE:FREQ=WEEKLY;COUNT=2"
        moved = (
            "UID:noon\nRECURRENCE-ID;TZID=Europe/Paris:20270122T120000\n"
            "DTSTART;TZID=Europe/Paris:20270122T150000\nSUMMARY:Extra class")
        self.import_file(make_file(series, moved))
        self.assertEqual(len(self.list_starts("Class")), 2)
        self.assertEqual(self.list_starts("Extra class"), ["2027-01-22T14:00:00Z"])

    def test_changed_days_without_their_series_are_events(self):
        days = []
        for day in ("20270122", "20270129"):
            days.append(
                f"UID:noon\nRECURRENCE-ID;TZID=Europe/Paris:{day}T120000\n"
                f"DTSTART;TZID=Europe/Paris:{day}T150000\nSUMMARY:Extra class")
        content = make_file(*days)
        self.assertEqual(self.look_inside(content)[0]["event_count"], 2)
        self.assertEqual(self.import_file(content)["added"], 2)
        self.assertEqual(self.list_starts("Extra class"), ["2027-01-22T14:00:00Z", "2027-01-29T14:00:00Z"])
        self.assertEqual(self.import_file(content)["unchanged"], 2)
        exported = self.export()
        self.assertEqual(exported.count(b"UID:noon\r\n"), 2)
        self.assertEqual(self.import_file(exported)["unchanged"], 2)

    def test_an_unusual_rule_can_still_be_edited(self):
        rule = "FREQ=MONTHLY;BYDAY=MO,TU;BYSETPOS=1"
        self.import_file(make_file(NOON + f"SUMMARY:Class\nRRULE:{rule}"))
        event = self.get_by_title("Class")
        path = f"/v1/events/{event['id']}?scope=all&at={event['start']}"
        changed = self.call_ok("PATCH", path, {
            "base_revision": 1, "title": "Course", "rrule": rule + ";COUNT=3"}, schema="Event")
        self.assertEqual(changed["rrule"], rule + ";COUNT=3")
        self.assert_refused(400, "PATCH", path, {"base_revision": 2, "rrule": "FREQ=DAILY;BYSETPOS=1"})


if __name__ == "__main__":
    unittest.main()
