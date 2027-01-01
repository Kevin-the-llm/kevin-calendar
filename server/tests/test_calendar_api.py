"""Tests for the calls about calendars, events and zones."""

import unittest

from openapi_schema_validator import OAS30Validator
from service_for_tests import ServiceForTests
from test_contracts import load_spec

LUNCH_ID = "11111111-1111-4111-8111-111111111111"
TRIP_ID = "22222222-2222-4222-8222-222222222222"


class CalendarApiTestCase(unittest.TestCase):
    """Helpers for calls that should work."""

    def setUp(self):
        self.service = ServiceForTests(self)
        self.calendar_id = self.list_calendars()[0]["id"]

    def call_ok(self, method, path, body=None, schema=None, token="alex"):
        """Makes a call that must succeed, and returns its answer."""
        status, answer = self.service.call(method, path, body, token=token)
        self.assertIn(status, (200, 201), answer)
        if schema:
            self.assert_matches_schema(answer, schema)
        return answer

    def assert_matches_schema(self, body, schema_name):
        components = load_spec()["components"]
        schema = {"$ref": f"#/components/schemas/{schema_name}", "components": components}
        OAS30Validator(schema).validate(body)

    def assert_refused(self, status, method, path, body=None, token="alex"):
        actual_status, answer = self.service.call(method, path, body, token=token)
        self.assertEqual(actual_status, status, answer)
        return answer

    def list_calendars(self, token="alex"):
        return self.call_ok("GET", "/v1/calendars", schema="CalendarList", token=token)["calendars"]

    def make_event(self, event_id=LUNCH_ID, token="alex", **fields):
        event = {
            "id": event_id,
            "calendar_id": self.calendar_id,
            "title": "Lunch",
            "all_day": False,
            "start": "2026-12-26T12:30",
            "end": "2026-12-26T14:30",
            "time_zone": "Europe/Paris",
        }
        event.update(fields)
        return self.call_ok("POST", "/v1/events", event, schema="Event", token=token)

    def list_titles(self, first_day, day_after, token="alex"):
        path = f"/v1/instances?from={first_day}&to={day_after}"
        answer = self.call_ok("GET", path, schema="InstanceList", token=token)
        return [instance["title"] for instance in answer["instances"]]


class CalendarsTest(CalendarApiTestCase):
    def test_everyone_starts_with_one_calendar(self):
        [calendar] = self.list_calendars()
        self.assertEqual((calendar["name"], calendar["colour"]), ("Personal", "indigo"))
        self.assertEqual(self.list_calendars(), [calendar])

    def test_a_calendar_can_be_made_changed_and_deleted(self):
        family = self.call_ok(
            "POST", "/v1/calendars", {"name": " Family ", "colour": "teal"}, schema="Calendar")
        self.assertEqual((family["name"], family["position"]), ("Family", 1))
        path = f"/v1/calendars/{family['id']}"
        self.call_ok("PATCH", path, {"name": "Our family"}, schema="Calendar")
        self.call_ok("PUT", path + "/mine", {"shown": False}, schema="Calendar")
        changed = self.list_calendars()[1]
        self.assertEqual((changed["name"], changed["shown"], changed["colour"]), ("Our family", False, "teal"))
        self.call_ok("DELETE", path, schema="Done")
        self.assertEqual(len(self.list_calendars()), 1)

    def test_the_last_calendar_stays(self):
        self.assert_refused(400, "DELETE", f"/v1/calendars/{self.calendar_id}")

    def test_wrong_calendars_are_refused(self):
        for body in ({"name": " ", "colour": "teal"}, {"name": "Work"}, {"name": "Work", "colour": "pink"},
                     {"name": "Work", "colour": "#c2185b"}, {"name": "Work", "colour": ["teal"]}):
            with self.subTest(body=body):
                self.assert_refused(400, "POST", "/v1/calendars", body)

    def test_a_stranger_sees_and_changes_nothing(self):
        self.make_event()
        calendar_path = f"/v1/calendars/{self.calendar_id}"
        event_path = f"/v1/events/{LUNCH_ID}"
        self.assertEqual(self.list_titles("2026-12-01", "2027-01-01", token="sam"), [])
        for method, path, body in [
            ("PATCH", calendar_path, {"name": "Mine"}),
            ("PUT", calendar_path + "/mine", {"shown": False}),
            ("DELETE", calendar_path, None),
            ("GET", event_path, None),
            ("PATCH", event_path, {"base_revision": 1, "title": "Mine"}),
            ("DELETE", event_path, None),
            ("POST", event_path + "/restore", None),
        ]:
            with self.subTest(method=method, path=path):
                self.assert_refused(404, method, path, body, token="sam")
        self.assertEqual(self.call_ok("GET", event_path)["title"], "Lunch")


class EventsTest(CalendarApiTestCase):
    def test_a_new_event_can_be_read(self):
        event = self.make_event(location="Mum and Dad's", colour="red")
        self.assertEqual(self.call_ok("GET", f"/v1/events/{LUNCH_ID}", schema="Event"), event)
        self.assertEqual((event["revision"], event["busy"], event["visibility"]), (1, True, "default"))

    def test_making_the_same_event_twice_keeps_one(self):
        self.make_event()
        self.make_event()
        self.assertEqual(self.list_titles("2026-12-26", "2026-12-27"), ["Lunch"])

    def test_a_timed_event_is_listed_in_utc(self):
        self.make_event()
        [instance] = self.call_ok("GET", "/v1/instances?from=2026-12-26&to=2026-12-27")["instances"]
        self.assertEqual(
            (instance["start"], instance["end"]), ("2026-12-26T11:30:00Z", "2026-12-26T13:30:00Z"))

    def test_a_flight_ends_in_another_zone(self):
        self.make_event(
            start="2026-12-28T10:30", end="2026-12-28T13:05", end_time_zone="America/New_York")
        [instance] = self.call_ok("GET", "/v1/instances?from=2026-12-28&to=2026-12-29")["instances"]
        self.assertEqual(instance["end"], "2026-12-28T18:05:00Z")

    def test_days_are_days_in_the_persons_zone(self):
        # 00:30 in Paris is still the day before in UTC.
        self.make_event(start="2026-12-27T00:30", end="2026-12-27T01:00")
        self.assertEqual(self.list_titles("2026-12-26", "2026-12-27"), [])
        self.assertEqual(self.list_titles("2026-12-27", "2026-12-28"), ["Lunch"])

    def test_an_event_over_several_days_is_on_each_of_them(self):
        self.make_event(TRIP_ID, title="Trip", all_day=True, start="2026-12-29", end="2026-12-31")
        for first_day, day_after, titles in [
            ("2026-12-28", "2026-12-29", []),
            ("2026-12-29", "2026-12-30", ["Trip"]),
            ("2026-12-30", "2026-12-31", ["Trip"]),
            ("2026-12-31", "2027-01-01", []),
        ]:
            with self.subTest(first_day=first_day):
                self.assertEqual(self.list_titles(first_day, day_after), titles)

    def test_an_event_without_a_length_is_listed(self):
        self.make_event(start="2026-12-26T00:00", end="2026-12-26T00:00")
        self.assertEqual(self.list_titles("2026-12-26", "2026-12-27"), ["Lunch"])
        self.assertEqual(self.list_titles("2026-12-25", "2026-12-26"), [])

    def test_a_timed_event_can_become_an_all_day_one(self):
        self.make_event()
        change = {"base_revision": 1, "all_day": True, "start": "2026-12-26", "end": "2026-12-27"}
        event = self.call_ok("PATCH", f"/v1/events/{LUNCH_ID}", change, schema="Event")
        self.assertIsNone(event["time_zone"])

    def test_an_event_can_move_to_another_calendar(self):
        self.make_event()
        family = self.call_ok("POST", "/v1/calendars", {"name": "Family", "colour": "teal"})
        self.call_ok("PATCH", f"/v1/events/{LUNCH_ID}", {"base_revision": 1, "calendar_id": family["id"]})
        [instance] = self.call_ok("GET", "/v1/instances?from=2026-12-26&to=2026-12-27")["instances"]
        self.assertEqual(instance["calendar_id"], family["id"])

    def test_a_deleted_event_can_be_restored(self):
        self.make_event()
        self.call_ok("DELETE", f"/v1/events/{LUNCH_ID}", schema="Done")
        self.assert_refused(404, "GET", f"/v1/events/{LUNCH_ID}")
        self.assertEqual(self.list_titles("2026-12-26", "2026-12-27"), [])
        self.call_ok("POST", f"/v1/events/{LUNCH_ID}/restore", schema="Event")
        self.assertEqual(self.list_titles("2026-12-26", "2026-12-27"), ["Lunch"])

    def test_wrong_events_are_refused(self):
        right_event = {
            "id": TRIP_ID, "calendar_id": self.calendar_id, "all_day": False,
            "start": "2026-12-26T12:30", "end": "2026-12-26T14:30", "time_zone": "Europe/Paris",
        }
        for wrong_fields in [
            {"id": "not-a-uuid"},
            {"start": "2026-12-26"},
            {"start": "2026-12-26T9:30"},
            {"start": "2026-02-30T09:30"},
            {"end": "2026-12-26T12:00"},
            {"time_zone": None},
            {"time_zone": "Mars/Olympus"},
            {"all_day": True},
            {"all_day": True, "start": "2026-12-26", "end": "2026-12-26"},
            {"start": "0026-12-26T12:30"},
            {"title": 5},
            {"title": "x" * 1001},
            {"colour": "pink"},
        ]:
            with self.subTest(wrong_fields=wrong_fields):
                self.assert_refused(400, "POST", "/v1/events", {**right_event, **wrong_fields})
        self.assert_refused(404, "POST", "/v1/events", {**right_event, "calendar_id": "c_unknown"})

    def test_wrong_ranges_are_refused(self):
        for query in ("", "from=2026-12-26", "from=2026-12-26&to=2026-12-26", "from=2026-01-01&to=2028-01-01"):
            with self.subTest(query=query):
                self.assert_refused(400, "GET", "/v1/instances?" + query)


class ConflictTest(CalendarApiTestCase):
    def setUp(self):
        super().setUp()
        self.make_event()
        self.path = f"/v1/events/{LUNCH_ID}"
        self.call_ok("PATCH", self.path, {"base_revision": 1, "title": "Boxing Day lunch"})

    def test_changes_to_different_fields_are_both_kept(self):
        event = self.call_ok("PATCH", self.path, {"base_revision": 1, "location": "Home"})
        self.assertEqual((event["title"], event["location"]), ("Boxing Day lunch", "Home"))
        self.assertEqual(event["revision"], 3)

    def test_a_change_to_the_same_field_is_refused(self):
        answer = self.assert_refused(409, "PATCH", self.path, {"base_revision": 1, "title": "Dinner"})
        self.assert_matches_schema(answer, "Conflict")
        self.assertEqual(answer["code"], "changed_elsewhere")
        self.assertEqual(answer["event"]["title"], "Boxing Day lunch")

    def test_two_changes_to_the_times_are_not_merged(self):
        self.call_ok("PATCH", self.path, {"base_revision": 2, "end": "2026-12-26T16:00"})
        answer = self.assert_refused(
            409, "PATCH", self.path, {"base_revision": 2, "start": "2026-12-26T13:00"})
        self.assertEqual(answer["code"], "changed_elsewhere")

    def test_sending_the_same_change_again_is_fine(self):
        event = self.call_ok("PATCH", self.path, {"base_revision": 1, "title": "Boxing Day lunch"})
        self.assertEqual(event["revision"], 2)

    def test_a_change_to_a_deleted_event_is_refused(self):
        self.call_ok("DELETE", self.path)
        answer = self.assert_refused(409, "PATCH", self.path, {"base_revision": 2, "title": "Dinner"})
        self.assertEqual(answer["code"], "deleted_elsewhere")


class ZonesTest(CalendarApiTestCase):
    def test_zones_have_the_offset_of_the_day(self):
        for day, offset in (("2026-12-25", 60), ("2026-07-14", 120)):
            with self.subTest(day=day):
                answer = self.call_ok("GET", f"/v1/zones?day={day}", schema="ZoneList")
                self.assertIn({"name": "Europe/Paris", "offset_minutes": offset}, answer["zones"])

    def test_offsets_of_one_zone(self):
        path = "/v1/zone-offsets?zone=Europe/Paris&from=2026-10-01&to=2026-11-01"
        answer = self.call_ok("GET", path, schema="ZoneOffsets")
        self.assertEqual(answer["offsets"][1], {"from": "2026-10-25T01:00:00Z", "offset_minutes": 60})


if __name__ == "__main__":
    unittest.main()
