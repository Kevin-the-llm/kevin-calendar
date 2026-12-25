"""Tests for repeating events, through the calls."""

import datetime
import unittest

from kevincal.housekeeping import Housekeeping
from kevincal.store import instances
from test_calendar_api import LUNCH_ID, CalendarApiTestCase

SERIES_PATH = f"/v1/events/{LUNCH_ID}"


class SeriesTestCase(CalendarApiTestCase):
    """A sync on four Mondays at 9:00 in Paris."""

    def setUp(self):
        super().setUp()
        self.make_event(
            title="Sync", start="2027-01-04T09:00", end="2027-01-04T10:00", rrule="FREQ=WEEKLY;BYDAY=MO;COUNT=4")

    def list_occurrences(self, first_day="2027-01-01", day_after="2027-03-01"):
        """Returns (title, start in UTC without seconds) of each instance."""
        answer = self.call_ok("GET", f"/v1/instances?from={first_day}&to={day_after}", schema="InstanceList")
        return [(instance["title"], instance["start"][5:16]) for instance in answer["instances"]]

    def change(self, scope, recurrence_id, base_revision=1, **fields):
        path = f"{SERIES_PATH}?scope={scope}&at={recurrence_id}"
        return self.call_ok("PATCH", path, {"base_revision": base_revision, **fields}, schema="Event")

    def delete(self, scope, recurrence_id):
        self.call_ok("DELETE", f"{SERIES_PATH}?scope={scope}&at={recurrence_id}", schema="Done")


class SeriesTest(SeriesTestCase):
    def test_a_series_is_on_each_of_its_days(self):
        self.assertEqual(self.list_occurrences(), [
            ("Sync", "01-04T08:00"), ("Sync", "01-11T08:00"),
            ("Sync", "01-18T08:00"), ("Sync", "01-25T08:00")])

    def test_the_clock_time_stays_when_the_clocks_change(self):
        self.change("all", "2027-01-04T09:00", rrule="FREQ=WEEKLY;BYDAY=MO")
        self.assertEqual(
            self.list_occurrences("2027-03-22", "2027-04-01"),
            [("Sync", "03-22T08:00"), ("Sync", "03-29T07:00")])

    def test_one_occurrence_can_be_read(self):
        event = self.call_ok("GET", SERIES_PATH + "?at=2027-01-11T09:00", schema="Event")
        self.assertEqual((event["start"], event["end"]), ("2027-01-11T09:00", "2027-01-11T10:00"))
        self.assert_refused(404, "GET", SERIES_PATH + "?at=2027-01-12T09:00")

    def test_a_series_without_an_end_goes_on_past_what_is_written(self):
        self.change("all", "2027-01-04T09:00", rrule="FREQ=YEARLY")
        self.assertEqual(self.list_occurrences("2045-01-01", "2046-01-01"), [("Sync", "01-04T08:00")])
        # The last written year is in neither part twice.
        for year in range(2027, 2034):
            with self.subTest(year=year):
                self.assertEqual(len(self.list_occurrences(f"{year}-01-01", f"{year + 1}-01-01")), 1)

    def test_rules_that_the_app_can_not_make_are_refused(self):
        for rule in [
            "every day", "FREQ=HOURLY", "FREQ=DAILY;FREQ=DAILY", "FREQ=DAILY;COUNT=0", "INTERVAL=2",
            "FREQ=DAILY;COUNT=2;UNTIL=20270201", "FREQ=DAILY;UNTIL=20270231", "FREQ=DAILY;UNTIL=20260101",
            "FREQ=WEEKLY;BYDAY=1MO", "FREQ=MONTHLY;BYDAY=MO", "FREQ=MONTHLY;BYDAY=1MO,2TU",
            "FREQ=MONTHLY;BYDAY=1MO;BYMONTHDAY=20", "FREQ=YEARLY;BYMONTH=2;BYMONTHDAY=30", "", 7,
        ]:
            with self.subTest(rule=rule):
                self.assert_refused(400, "PATCH", SERIES_PATH, {"base_revision": 1, "rrule": rule})


class ScopeTest(SeriesTestCase):
    def test_changing_one_occurrence(self):
        changed = self.change("this", "2027-01-11T09:00", start="2027-01-12T11:00", end="2027-01-12T12:00")
        self.assertEqual(
            (changed["series_id"], changed["recurrence_id"], changed["rrule"]),
            (LUNCH_ID, "2027-01-11T09:00", None))
        self.assertEqual(
            [start for _title, start in self.list_occurrences()],
            ["01-04T08:00", "01-12T10:00", "01-18T08:00", "01-25T08:00"])

    def test_a_changed_occurrence_is_an_event_of_its_own(self):
        changed = self.change("this", "2027-01-11T09:00", title="Long sync")
        path = f"/v1/events/{changed['id']}"
        self.call_ok("PATCH", path, {"base_revision": 1, "title": "Longer sync"})
        self.assertEqual(self.list_occurrences()[1][0], "Longer sync")
        self.assert_refused(400, "PATCH", path, {"base_revision": 2, "rrule": "FREQ=DAILY"})
        self.call_ok("DELETE", path)
        self.assertEqual(len(self.list_occurrences()), 3)
        self.call_ok("POST", path + "/restore")
        self.assertEqual(self.list_occurrences()[1][0], "Longer sync")

    def test_changing_an_occurrence_that_was_changed_elsewhere(self):
        self.change("this", "2027-01-11T09:00", title="Long sync")
        path = f"{SERIES_PATH}?scope=this&at=2027-01-11T09:00"
        answer = self.assert_refused(409, "PATCH", path, {"base_revision": 1, "title": "Short sync"})
        self.assertEqual((answer["code"], answer["event"]["title"]), ("changed_elsewhere", "Long sync"))

    def test_changing_this_and_the_following(self):
        new_series = self.change(
            "following", "2027-01-18T09:00", title="Late sync", start="2027-01-18T14:00", end="2027-01-18T15:00")
        self.assertEqual(new_series["rrule"], "FREQ=WEEKLY;BYDAY=MO;COUNT=2")
        self.assertEqual(self.list_occurrences(), [
            ("Sync", "01-04T08:00"), ("Sync", "01-11T08:00"),
            ("Late sync", "01-18T13:00"), ("Late sync", "01-25T13:00")])

    def test_moving_the_following_to_another_weekday_keeps_the_number_of_times(self):
        new_series = self.change(
            "following", "2027-01-18T09:00", start="2027-01-19T09:00", end="2027-01-19T10:00",
            rrule="FREQ=WEEKLY;BYDAY=TU;COUNT=4")
        self.assertEqual(new_series["rrule"], "FREQ=WEEKLY;BYDAY=TU;COUNT=2")
        self.assertEqual(self.list_occurrences(), [
            ("Sync", "01-04T08:00"), ("Sync", "01-11T08:00"), ("Sync", "01-19T08:00"), ("Sync", "01-26T08:00")])

    def test_changed_and_deleted_occurrences_go_with_the_new_series(self):
        self.change("this", "2027-01-18T09:00", title="Long sync")
        self.delete("this", "2027-01-25T09:00")
        self.change("following", "2027-01-11T09:00", base_revision=2, start="2027-01-11T10:00", end="2027-01-11T11:00")
        self.assertEqual(self.list_occurrences(), [
            ("Sync", "01-04T08:00"), ("Sync", "01-11T09:00"), ("Long sync", "01-18T09:00")])

    def test_changing_all_moves_every_occurrence_as_much(self):
        self.change("this", "2027-01-18T09:00", title="Long sync")
        self.delete("this", "2027-01-25T09:00")
        self.change(
            "all", "2027-01-11T09:00", base_revision=2, location="Kitchen",
            start="2027-01-12T10:30", end="2027-01-12T11:00", rrule="FREQ=WEEKLY;BYDAY=TU;COUNT=4")
        self.assertEqual(self.list_occurrences(), [
            ("Sync", "01-05T09:30"), ("Sync", "01-12T09:30"), ("Long sync", "01-19T09:30")])
        answer = self.call_ok("GET", "/v1/instances?from=2027-01-19&to=2027-01-20")
        self.assertEqual(answer["instances"][0]["location"], "Kitchen")

    def test_an_occurrence_with_its_own_time_keeps_it(self):
        self.change("this", "2027-01-18T09:00", start="2027-01-19T15:00", end="2027-01-19T16:00")
        self.change("all", "2027-01-04T09:00", title="Weekly sync", start="2027-01-04T08:00", end="2027-01-04T09:00")
        self.assertEqual(self.list_occurrences()[2], ("Weekly sync", "01-19T14:00"))

    def test_a_series_can_become_all_day(self):
        self.change("all", "2027-01-11T09:00", all_day=True, start="2027-01-11", end="2027-01-12")
        answer = self.call_ok("GET", "/v1/instances?from=2027-01-01&to=2027-03-01", schema="InstanceList")
        self.assertEqual(
            [instance["start"] for instance in answer["instances"]],
            ["2027-01-04", "2027-01-11", "2027-01-18", "2027-01-25"])

    def test_a_series_that_changed_elsewhere_is_not_changed(self):
        self.change("all", "2027-01-04T09:00", title="Weekly sync")
        for scope in ("following", "all"):
            with self.subTest(scope=scope):
                path = f"{SERIES_PATH}?scope={scope}&at=2027-01-11T09:00"
                answer = self.assert_refused(409, "PATCH", path, {"base_revision": 1, "location": "Kitchen"})
                self.assert_matches_schema(answer, "Conflict")

    def test_deleting_one_occurrence_and_bringing_it_back(self):
        self.delete("this", "2027-01-11T09:00")
        self.assertEqual(len(self.list_occurrences()), 3)
        self.call_ok("POST", SERIES_PATH + "/restore?at=2027-01-11T09:00", schema="Event")
        self.assertEqual(len(self.list_occurrences()), 4)

    def test_deleting_the_following_and_bringing_them_back(self):
        self.change("this", "2027-01-18T09:00", title="Long sync")
        self.delete("following", "2027-01-11T09:00")
        self.assertEqual(self.list_occurrences(), [("Sync", "01-04T08:00")])
        self.call_ok("PATCH", SERIES_PATH, {"base_revision": 2, "rrule": "FREQ=WEEKLY;BYDAY=MO;COUNT=4"})
        self.assertEqual(self.list_occurrences()[2][0], "Long sync")

    def test_deleting_all(self):
        self.change("this", "2027-01-18T09:00", title="Long sync")
        for scope, recurrence_id in (("all", "2027-01-11T09:00"), ("following", "2027-01-04T09:00")):
            with self.subTest(scope=scope):
                self.delete(scope, recurrence_id)
                self.assertEqual(self.list_occurrences(), [])
                self.call_ok("POST", SERIES_PATH + "/restore")
                self.assertEqual(len(self.list_occurrences()), 4)

    def test_wrong_scopes_are_refused(self):
        body = {"base_revision": 1, "title": "Long sync"}
        for status, query in ((400, "scope=this"), (400, "scope=some&at=2027-01-04T09:00"),
                              (404, "scope=this&at=2027-01-05T09:00"), (404, "scope=all&at=2027-01-05T09:00")):
            with self.subTest(query=query):
                self.assert_refused(status, "PATCH", f"{SERIES_PATH}?{query}", body)
                self.assert_refused(status, "DELETE", f"{SERIES_PATH}?{query}")

    def test_one_occurrence_can_not_repeat_or_move_to_another_calendar(self):
        family = self.call_ok("POST", "/v1/calendars", {"name": "Family", "colour": "teal"})
        for fields in ({"rrule": "FREQ=DAILY"}, {"calendar_id": family["id"]}):
            with self.subTest(fields=fields):
                path = f"{SERIES_PATH}?scope=this&at=2027-01-11T09:00"
                self.assert_refused(400, "PATCH", path, {"base_revision": 1, **fields})
        self.change("this", "2027-01-11T09:00", title="Long sync")
        moved = self.change("all", "2027-01-04T09:00", calendar_id=family["id"])
        self.assertEqual(moved["calendar_id"], family["id"])
        self.call_ok("DELETE", f"/v1/calendars/{self.calendar_id}")
        self.assertEqual(len(self.list_occurrences()), 4)

    def test_a_stranger_can_not_touch_a_series(self):
        for method, body in (("PATCH", {"base_revision": 1, "title": "Mine"}), ("DELETE", None)):
            for scope in ("this", "following", "all"):
                with self.subTest(method=method, scope=scope):
                    path = f"{SERIES_PATH}?scope={scope}&at=2027-01-11T09:00"
                    self.assert_refused(404, method, path, body, token="sam")


class StartBesideTheRuleTest(SeriesTestCase):
    def test_a_start_that_the_rule_skips_is_not_counted(self):
        # A Tuesday, and then three Mondays.
        self.change("all", "2027-01-04T09:00", start="2027-01-05T09:00", end="2027-01-05T10:00",
                    rrule="FREQ=WEEKLY;BYDAY=MO;COUNT=3")
        self.change("following", "2027-01-18T09:00", base_revision=2, title="Moved")
        self.assertEqual(self.list_occurrences(), [
            ("Sync", "01-05T08:00"), ("Sync", "01-11T08:00"),
            ("Moved", "01-18T08:00"), ("Moved", "01-25T08:00")])


class HousekeepingTest(SeriesTestCase):
    def test_long_series_are_written_out_further_as_time_passes(self):
        self.change("all", "2027-01-04T09:00", rrule="FREQ=WEEKLY;BYDAY=MO")
        store = self.service.services.events.instances
        self.assertEqual(store.extend(), 0)
        store.today = lambda: datetime.date.today() + datetime.timedelta(days=100)
        Housekeeping(self.service.services.events).run_once()
        row = self.service.database.row("SELECT written_until FROM events")
        written_ahead = datetime.date.fromisoformat(row["written_until"]) - store.today()
        self.assertEqual(written_ahead.days, instances.DAYS_AHEAD)

    def test_a_series_that_began_long_ago_is_written_out_past_today(self):
        self.change(
            "all", "2027-01-04T09:00", start="1995-01-02T09:00", end="1995-01-02T10:00", rrule="FREQ=DAILY")
        self.assertEqual(self.service.services.events.instances.extend(), 0)

    def test_a_series_that_ends_is_written_out_once(self):
        store = self.service.services.events.instances
        store.today = lambda: datetime.date(2040, 1, 1)
        self.assertEqual(store.extend(), 0)


if __name__ == "__main__":
    unittest.main()
