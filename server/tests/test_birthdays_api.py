"""Tests for birthdays, through the calls."""

import unittest

from service_for_tests import SAM
from test_calendar_api import LUNCH_ID, CalendarApiTestCase

BIRTHDAY_PATH = f"/v1/events/{LUNCH_ID}"
RULE_FOR_LEAP_DAY = "FREQ=MONTHLY;INTERVAL=12;BYMONTHDAY=-1"


class BirthdaysTest(CalendarApiTestCase):
    def make_birthday(self, **fields):
        birthday = {
            "title": "Mia's birthday", "kind": "birthday", "all_day": True, "time_zone": None, "busy": False,
            "start": "1990-03-14", "end": "1990-03-15", "rrule": "FREQ=YEARLY", "birth_year": 1990,
        }
        return self.make_event(**{**birthday, **fields})

    def list_days(self, first_day, day_after):
        """Returns (kind, day) of each instance."""
        answer = self.call_ok("GET", f"/v1/instances?from={first_day}&to={day_after}", schema="InstanceList")
        return [(instance["kind"], instance["start"]) for instance in answer["instances"]]

    def test_a_birthday_is_there_every_year(self):
        birthday = self.make_birthday()
        self.assertEqual((birthday["kind"], birthday["birth_year"]), ("birthday", 1990))
        self.assertEqual(self.list_days("2027-03-01", "2027-04-01"), [("birthday", "2027-03-14")])

    def test_someone_born_on_a_leap_day_has_one_each_year(self):
        self.make_birthday(start="1992-02-29", end="1992-03-01", rrule=RULE_FOR_LEAP_DAY, birth_year=1992)
        self.assertEqual(self.list_days("2027-01-01", "2028-01-01"), [("birthday", "2027-02-28")])
        self.assertEqual(self.list_days("2028-01-01", "2029-01-01"), [("birthday", "2028-02-29")])

    def test_what_is_no_birthday_is_refused(self):
        right_birthday = {
            "id": LUNCH_ID, "calendar_id": self.calendar_id, "kind": "birthday", "all_day": True,
            "start": "1990-03-14", "end": "1990-03-15", "rrule": "FREQ=YEARLY", "birth_year": 1990,
        }
        for wrong_fields in [
            {"rrule": None}, {"rrule": "FREQ=MONTHLY"}, {"rrule": "FREQ=YEARLY;INTERVAL=2"},
            {"end": "1990-03-16"}, {"birth_year": 1991}, {"birth_year": "1990"}, {"birth_year": 1800},
            {"kind": "party"}, {"kind": "event"},
            {"all_day": False, "start": "1990-03-14T10:00", "end": "1990-03-14T11:00", "time_zone": "UTC"},
        ]:
            with self.subTest(wrong_fields=wrong_fields):
                self.assert_refused(400, "POST", "/v1/events", {**right_birthday, **wrong_fields})

    def test_a_change_covers_the_whole_birthday(self):
        self.make_birthday()
        change = {"base_revision": 1, "start": "2027-03-15", "end": "2027-03-16"}
        self.assert_refused(400, "PATCH", BIRTHDAY_PATH + "?scope=this&at=2027-03-14", change)
        self.assert_refused(400, "PATCH", BIRTHDAY_PATH + "?scope=following&at=2027-03-14", change)
        changed = self.call_ok("PATCH", BIRTHDAY_PATH + "?scope=all&at=2027-03-14", change, schema="Event")
        self.assertEqual((changed["start"], changed["birth_year"]), ("1990-03-15", 1990))

    def test_a_year_can_be_added_from_a_later_birthday(self):
        self.make_birthday(start="2027-03-14", end="2027-03-15", birth_year=None)
        # 13514 days before, like from 2027-03-14 to 1990-03-14.
        change = {"base_revision": 1, "start": "1993-03-14", "end": "1993-03-15", "birth_year": 1990}
        changed = self.call_ok("PATCH", BIRTHDAY_PATH + "?scope=all&at=2030-03-14", change, schema="Event")
        self.assertEqual((changed["start"], changed["birth_year"]), ("1990-03-14", 1990))
        self.assertEqual(self.list_days("2027-01-01", "2028-01-01"), [("birthday", "2027-03-14")])

    def test_the_kind_stays(self):
        self.make_birthday()
        changed = self.call_ok(
            "PATCH", BIRTHDAY_PATH, {"base_revision": 1, "kind": "event", "birth_year": None}, schema="Event")
        self.assertEqual((changed["kind"], changed["birth_year"]), ("birthday", None))
        self.assert_refused(400, "PATCH", BIRTHDAY_PATH, {"base_revision": 2, "rrule": None})

    def test_a_private_birthday_does_not_show_what_it_is(self):
        self.make_birthday(visibility="private")
        self.call_ok("GET", "/v1/me", token="sam")
        self.call_ok("PUT", f"/v1/calendars/{self.calendar_id}/shares", {"user_id": SAM.id, "role": "read"})
        event = self.call_ok("GET", BIRTHDAY_PATH, schema="Event", token="sam")
        self.assertEqual((event["title"], event["kind"], event["birth_year"]), ("Free", "event", None))


if __name__ == "__main__":
    unittest.main()
