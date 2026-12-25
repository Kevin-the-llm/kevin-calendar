"""Tests for the reminders of calendars and events, through the calls."""

import unittest

from test_calendar_api import LUNCH_ID, CalendarApiTestCase

LUNCH_PATH = f"/v1/events/{LUNCH_ID}"


class RemindersTestCase(CalendarApiTestCase):
    def list_reminders(self):
        """Returns (day, own reminders) of each instance in January 2027."""
        answer = self.call_ok("GET", "/v1/instances?from=2027-01-01&to=2027-02-01", schema="InstanceList")
        return [(instance["start"][8:10], instance["reminders"]) for instance in answer["instances"]]

    def change(self, query="", base_revision=1, **fields):
        body = {"base_revision": base_revision, **fields}
        return self.call_ok("PATCH", LUNCH_PATH + query, body, schema="Event")

    def sync(self, cursor=None):
        path = "/v1/sync?from=2027-01-01&to=2027-02-01"
        if cursor is not None:
            path += f"&cursor={cursor}"
        return self.call_ok("GET", path, schema="Changes")


class CalendarRemindersTest(RemindersTestCase):
    def test_a_new_calendar_reminds_half_an_hour_before(self):
        [calendar] = self.list_calendars()
        self.assertEqual((calendar["reminders"], calendar["reminders_all_day"]), ([30], []))

    def test_a_person_can_change_them(self):
        path = f"/v1/calendars/{self.calendar_id}/mine"
        self.call_ok("PUT", path, {"reminders": [60, 10, 10], "reminders_all_day": [-540]}, schema="Calendar")
        [calendar] = self.list_calendars()
        self.assertEqual((calendar["reminders"], calendar["reminders_all_day"]), ([10, 60], [-540]))

    def test_wrong_reminders_are_refused(self):
        path = f"/v1/calendars/{self.calendar_id}/mine"
        for reminders in [None, 30, ["30"], [True], [-1440], [40321], [1, 2, 3, 4, 5, 6]]:
            with self.subTest(reminders=reminders):
                self.assert_refused(400, "PUT", path, {"reminders": reminders})


class EventRemindersTest(RemindersTestCase):
    def test_an_event_has_those_of_its_calendar_until_it_gets_its_own(self):
        event = self.make_event(start="2027-01-04T12:00", end="2027-01-04T13:00")
        self.assertIsNone(event["reminders"])
        event = self.change(reminders=[120])
        # Nobody else sees them, so there is nothing for them to run into.
        self.assertEqual((event["reminders"], event["revision"]), ([120], 1))
        self.assertEqual(self.list_reminders(), [("04", [120])])
        self.assertEqual(self.change(reminders=[])["reminders"], [])
        self.assertIsNone(self.change(reminders=None)["reminders"])

    def test_a_new_event_can_have_its_own(self):
        event = self.make_event(reminders=[5])
        self.assertEqual(event["reminders"], [5])

    def test_another_change_leaves_them_alone(self):
        self.make_event(reminders=[5])
        self.assertEqual(self.change(title="Long lunch")["reminders"], [5])

    def test_another_device_hears_of_a_change(self):
        self.make_event(start="2027-01-04T12:00", end="2027-01-04T13:00")
        cursor = self.sync()["cursor"]
        self.change(reminders=[120])
        changes = self.sync(cursor)
        self.assertEqual(changes["events"][0]["reminders"], [120])
        self.assertEqual(changes["instances"][0]["reminders"], [120])


class SeriesRemindersTest(RemindersTestCase):
    """A lunch on four Mondays."""

    def setUp(self):
        super().setUp()
        self.make_event(
            start="2027-01-04T12:00", end="2027-01-04T13:00", rrule="FREQ=WEEKLY;COUNT=4", reminders=[5])

    def test_all_occurrences_have_those_of_the_series(self):
        self.change("?scope=this&at=2027-01-11T12:00", title="Late lunch")
        self.change("?scope=all&at=2027-01-04T12:00", reminders=[15])
        self.assertEqual(self.list_reminders(), [("04", [15]), ("11", [15]), ("18", [15]), ("25", [15])])

    def test_one_occurrence_can_have_its_own(self):
        event = self.change("?scope=this&at=2027-01-11T12:00", reminders=[60])
        self.assertEqual((event["reminders"], event["series_id"]), ([60], LUNCH_ID))
        self.assertEqual(self.list_reminders(), [("04", [5]), ("11", [60]), ("18", [5]), ("25", [5])])

    def test_the_following_can_have_their_own(self):
        self.change("?scope=following&at=2027-01-18T12:00", reminders=[60])
        self.assertEqual(self.list_reminders(), [("04", [5]), ("11", [5]), ("18", [60]), ("25", [60])])

    def test_a_series_that_is_split_keeps_them_in_both_parts(self):
        self.change("?scope=following&at=2027-01-18T12:00", title="Long lunch")
        self.assertEqual(self.list_reminders(), [("04", [5]), ("11", [5]), ("18", [5]), ("25", [5])])


if __name__ == "__main__":
    unittest.main()
