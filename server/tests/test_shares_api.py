"""Tests for sharing calendars: every call about one, as every role."""

import unittest

from kevincal.models import Person
from service_for_tests import ALEX, SAM
from test_calendar_api import LUNCH_ID, TRIP_ID, CalendarApiTestCase

NEW_ID = "33333333-3333-4333-8333-333333333333"
DAYS = "from=2026-12-01&to=2027-02-01"
ROLES = ("owner", "manage", "write", "read", "freebusy", None)


class SharingTestCase(CalendarApiTestCase):
    """Alex has a calendar with a lunch and a private trip. Sam is at home too."""

    def setUp(self):
        super().setUp()
        self.shares_path = f"/v1/calendars/{self.calendar_id}/shares"
        self.make_event(description="At the pier", location="Pier 1")
        self.make_event(TRIP_ID, title="Surprise trip", visibility="private", colour="red")
        self.list_calendars(token="sam")

    def share(self, role, user_id=SAM.id, token="alex"):
        body = {"user_id": user_id, "role": role}
        return self.call_ok("PUT", self.shares_path, body, schema="Shares", token=token)

    def find_shared(self, token="sam"):
        """Returns Alex's calendar as someone else has it, or None."""
        for calendar in self.list_calendars(token=token):
            if calendar["id"] == self.calendar_id:
                return calendar
        return None

    def sync(self, cursor=None, token="sam"):
        path = f"/v1/sync?{DAYS}"
        if cursor is not None:
            path += f"&cursor={cursor}"
        return self.call_ok("GET", path, schema="Changes", token=token)


class AccessTest(SharingTestCase):
    """Each table has the status that every role gets, in the order of ROLES."""

    def assert_statuses(self, statuses, method, path, body=None):
        """Makes the call as each role. {calendar} in the path and in the body is
        Alex's calendar."""
        for role, status in zip(ROLES, statuses, strict=True):
            with self.subTest(role=role, method=method, path=path):
                # A new store each time, so that one try can't change the next.
                self.setUp()
                self.share_unless_owner(role)
                token = "alex" if role == "owner" else "sam"
                actual_status, answer = self.service.call(
                    method, path.replace("{calendar}", self.calendar_id), self.fill_in(body), token=token)
                self.assertEqual(actual_status, status, answer)

    def share_unless_owner(self, role):
        if role != "owner":
            self.share(role)

    def fill_in(self, body):
        if body is None:
            return None
        return {name: self.calendar_id if value == "{calendar}" else value for name, value in body.items()}

    def test_what_everyone_with_the_calendar_can_do(self):
        statuses = (200, 200, 200, 200, 200, 404)
        self.assert_statuses(statuses, "GET", f"/v1/events/{LUNCH_ID}")
        self.assert_statuses(statuses, "GET", f"/v1/events/{TRIP_ID}")
        self.assert_statuses(statuses, "PUT", "/v1/calendars/{calendar}/mine", {"shown": False})
        reminders = {"base_revision": 1, "reminders": [10]}
        self.assert_statuses(statuses, "PATCH", f"/v1/events/{LUNCH_ID}", reminders)

    def test_what_needs_the_right_to_change_events(self):
        statuses = (200, 200, 200, 403, 403, 404)
        self.assert_statuses(statuses, "PATCH", f"/v1/events/{LUNCH_ID}", {"base_revision": 1, "title": "Tea"})
        self.assert_statuses(statuses, "DELETE", f"/v1/events/{LUNCH_ID}")
        self.assert_statuses(statuses, "POST", f"/v1/events/{LUNCH_ID}/restore")
        new_event = {
            "id": NEW_ID, "calendar_id": "{calendar}", "title": "Tea", "all_day": True,
            "start": "2026-12-28", "end": "2026-12-29"}
        self.assert_statuses((201, 201, 201, 403, 403, 404), "POST", "/v1/events", new_event)

    def test_what_nobody_can_do_to_a_private_event_that_they_can_not_see(self):
        statuses = (200, 200, 403, 403, 403, 404)
        self.assert_statuses(statuses, "PATCH", f"/v1/events/{TRIP_ID}", {"base_revision": 1, "busy": False})
        self.assert_statuses(statuses, "DELETE", f"/v1/events/{TRIP_ID}")
        self.assert_statuses(statuses, "POST", f"/v1/events/{TRIP_ID}/restore")

    def test_what_needs_the_right_to_manage(self):
        statuses = (200, 200, 403, 403, 403, 404)
        self.assert_statuses(statuses, "PATCH", "/v1/calendars/{calendar}", {"name": "Home"})
        self.assert_statuses(statuses, "GET", "/v1/calendars/{calendar}/shares")
        share = {"user_id": "everyone", "role": "read"}
        self.assert_statuses(statuses, "PUT", "/v1/calendars/{calendar}/shares", share)

    def test_what_only_the_owner_can_do(self):
        statuses = (200, 403, 403, 403, 403, 404)
        self.assert_statuses(statuses, "POST", "/v1/calendars/{calendar}/feed")
        self.assert_statuses(statuses, "DELETE", "/v1/calendars/{calendar}/feed")
        # It is Alex's only calendar, so Alex can't delete it either.
        self.assert_statuses((400, 403, 403, 403, 403, 404), "DELETE", "/v1/calendars/{calendar}")

    def test_importing_into_a_calendar(self):
        body = {
            "file": "QkVHSU46VkNBTEVOREFSDQpFTkQ6VkNBTEVOREFSDQo=",
            "targets": [{"index": 0, "calendar_id": self.calendar_id}]}
        for role, status in (("write", 200), ("read", 403), ("freebusy", 403), (None, 404)):
            with self.subTest(role=role):
                self.share(role)
                self.assertEqual(self.service.call("POST", "/v1/import", body, token="sam")[0], status)


class WhatIsSeenTest(SharingTestCase):
    def list_seen(self, token="sam"):
        """Returns (title, place, whether the details are hidden) of each event."""
        answer = self.call_ok("GET", f"/v1/instances?{DAYS}", schema="InstanceList", token=token)
        return sorted((it["title"], it["location"], it["details_hidden"]) for it in answer["instances"])

    def test_the_details_that_each_role_sees(self):
        lunch = ("Lunch", "Pier 1", False)
        hidden = ("Busy", "", True)
        for role, expected in (
                ("manage", [lunch, ("Surprise trip", "", False)]),
                ("write", [hidden, lunch]),
                ("read", [hidden, lunch]),
                ("freebusy", [hidden, hidden]),
                (None, [])):
            with self.subTest(role=role):
                self.share(role)
                self.assertEqual(self.list_seen(), expected)

    def test_a_hidden_event_says_nothing_but_its_times(self):
        self.share("freebusy")
        event = self.call_ok("GET", f"/v1/events/{LUNCH_ID}", schema="Event", token="sam")
        self.assertTrue(event["details_hidden"])
        self.assertEqual((event["title"], event["description"], event["location"]), ("Busy", "", ""))
        self.assertEqual(event["start"], "2026-12-26T12:30")

    def test_a_search_does_not_give_hidden_words_away(self):
        self.share("read")
        for word, count in (("lunch", 1), ("surprise", 0), ("busy", 0)):
            with self.subTest(word=word):
                answer = self.call_ok("GET", f"/v1/search?q={word}", schema="SearchResults", token="sam")
                self.assertEqual(len(answer["upcoming"] + answer["earlier"]), count)

    def test_hidden_words_are_not_in_a_file(self):
        self.share("read")
        calendar_id = self.find_shared()["id"]
        user_id = SAM.id
        _calendar, content = self.service.services.exporter.write(user_id, calendar_id)
        self.assertIn(b"SUMMARY:Lunch", content)
        self.assertIn(b"SUMMARY:Busy", content)
        self.assertNotIn(b"Surprise", content)

    def test_a_conflict_does_not_give_hidden_words_away(self):
        self.share("write")
        self.call_ok("PATCH", f"/v1/events/{LUNCH_ID}", {
            "base_revision": 1, "title": "Secret lunch", "visibility": "private"})
        change = {"base_revision": 1, "title": "Tea"}
        answer = self.assert_refused(409, "PATCH", f"/v1/events/{LUNCH_ID}", change, token="sam")
        self.assertEqual(answer["event"]["title"], "Busy")

    def test_an_only_occurrence_can_be_private(self):
        self.share("write")
        path = f"/v1/events/{LUNCH_ID}"
        self.call_ok("PATCH", path, {"base_revision": 1, "rrule": "FREQ=DAILY;COUNT=2"})
        self.call_ok("PATCH", path + "?scope=this&at=2026-12-27T12:30", {"base_revision": 2, "visibility": "private"})
        self.assertEqual([title for title, _place, _hidden in self.list_seen()], ["Busy", "Busy", "Lunch"])

    def test_a_private_occurrence_can_not_be_taken_to_another_calendar(self):
        self.share("write")
        path = f"/v1/events/{LUNCH_ID}"
        self.call_ok("PATCH", path, {"base_revision": 1, "rrule": "FREQ=DAILY;COUNT=3"})
        self.call_ok("PATCH", path + "?scope=this&at=2026-12-27T12:30", {
            "base_revision": 2, "title": "Surprise", "visibility": "private"})
        own_calendar_id = self.list_calendars(token="sam")[0]["id"]
        move = {"base_revision": 2, "calendar_id": own_calendar_id}
        for query in ("", "?scope=all", "?scope=following&at=2026-12-26T12:30"):
            with self.subTest(query=query):
                self.assert_refused(403, "PATCH", path + query, move, token="sam")
        # The days after the private one are Sam's to move.
        self.call_ok("PATCH", path + "?scope=following&at=2026-12-28T12:30", move, token="sam")


class SharesTest(SharingTestCase):
    def test_a_shared_calendar_is_last_in_the_list(self):
        self.call_ok("PUT", f"/v1/calendars/{self.calendar_id}/mine", {"colour": "plum"})
        self.share("read")
        calendars = self.list_calendars(token="sam")
        self.assertEqual([it["role"] for it in calendars], ["owner", "read"])
        self.assertEqual(calendars[1]["owner"], {"id": ALEX.id, "name": "Alex"})
        self.assertEqual((calendars[1]["colour"], calendars[1]["shown"]), ("plum", True))

    def test_who_has_a_calendar(self):
        shares = self.share("read")
        self.assertEqual([(it["person"]["name"], it["role"]) for it in shares["shares"]], [
            ("Alex", "owner"), ("Sam", "read")])
        self.assertEqual(len(self.share(None)["shares"]), 1)
        self.assertIsNone(self.find_shared())

    def test_an_app_starts_again_when_it_may_see_something_else(self):
        for role in ("manage", "freebusy", None):
            with self.subTest(role=role):
                cursor = self.sync()["cursor"]
                self.share(role)
                self.assertTrue(self.sync(cursor)["reset"])
        cursor = self.sync()["cursor"]
        self.share(None)
        self.assertFalse(self.sync(cursor)["reset"], "nothing changed")

    def test_everyone_can_leave_a_calendar(self):
        self.share("read")
        shares = self.share(None, token="sam")
        self.assertEqual(shares, {"shares": [], "everyone": None})
        self.assertIsNone(self.find_shared())

    def test_the_owner_stays(self):
        self.share("manage")
        for token in ("alex", "sam"):
            body = {"user_id": ALEX.id, "role": None}
            self.assert_refused(400, "PUT", self.shares_path, body, token=token)

    def test_what_can_not_be_shared(self):
        for body in (
                {"user_id": "u_nobody@example.com", "role": "read"},
                {"user_id": SAM.id, "role": "owner"},
                {"user_id": SAM.id}):
            with self.subTest(body=body):
                self.assert_refused(400, "PUT", self.shares_path, body)

    def test_nobody_gets_to_change_a_subscription(self):
        body = {"holidays": {"country": "FR"}, "colour": "green"}
        calendar_id = self.call_ok("POST", "/v1/subscriptions", body)["id"]
        path = f"/v1/calendars/{calendar_id}/shares"
        self.assert_refused(400, "PUT", path, {"user_id": SAM.id, "role": "write"})
        self.call_ok("PUT", path, {"user_id": SAM.id, "role": "read"})
        self.assertEqual(self.list_calendars(token="sam")[-1]["reminders"], [])


class FamilyCalendarTest(SharingTestCase):
    def make_family_calendar(self):
        body = {"name": "Family", "colour": "teal", "for_household": True}
        return self.call_ok("POST", "/v1/calendars", body, schema="Calendar")

    def list_roles_in_family(self, token):
        return [it["role"] for it in self.list_calendars(token=token) if it["name"] == "Family"]

    def offers_family(self, token="alex"):
        return self.call_ok("GET", "/v1/me", schema="Me", token=token)["offers_family"]

    def test_everyone_gets_it_now_and_later(self):
        self.service.auth.people_by_token["kim"] = Person("u_kim@example.com", "Kim")
        self.make_family_calendar()
        self.assertEqual(self.list_roles_in_family("sam"), ["write"])
        self.assertEqual(self.list_roles_in_family("kim"), ["write"])

    def test_who_left_does_not_get_it_again(self):
        path = f"/v1/calendars/{self.make_family_calendar()['id']}/shares"
        self.call_ok("PUT", path, {"user_id": SAM.id, "role": None}, token="sam")
        self.assertEqual(self.list_roles_in_family("sam"), [])

    def test_it_is_offered_to_the_first_person_until_there_is_one(self):
        self.assertTrue(self.offers_family())
        self.assertFalse(self.offers_family(token="sam"))
        self.make_family_calendar()
        self.assertFalse(self.offers_family())

    def test_the_offer_can_be_declined(self):
        self.call_ok("PUT", "/v1/settings", {"declined_family": True}, schema="Settings")
        self.assertFalse(self.offers_family())


class ShareRequestsTest(SharingTestCase):
    def ask(self):
        """Sam asks Alex twice, which is the same as once."""
        for _try in range(2):
            self.call_ok("POST", "/v1/share-requests", {"user_id": ALEX.id}, token="sam")
        return self.sync(token="alex")["share_requests"]

    def test_asking_someone(self):
        requests = self.ask()
        self.assertEqual([it["person"] for it in requests], [{"id": SAM.id, "name": "Sam"}])
        self.assertEqual(self.sync()["share_requests"], [])

    def test_sharing_a_calendar_answers_the_request(self):
        self.ask()
        self.share("read")
        self.assertEqual(self.sync(token="alex")["share_requests"], [])

    def test_saying_no(self):
        path = f"/v1/share-requests/{self.ask()[0]['id']}"
        self.assert_refused(404, "DELETE", path, token="sam")
        self.call_ok("DELETE", path)
        self.assertEqual(self.sync(token="alex")["share_requests"], [])

    def test_nobody_outside_the_household_is_asked(self):
        for user_id in ("u_nobody@example.com", SAM.id):
            self.assert_refused(400, "POST", "/v1/share-requests", {"user_id": user_id}, token="sam")


if __name__ == "__main__":
    unittest.main()
