"""Tests for calendars that come from an address, holidays, and secret addresses."""

import base64
import contextlib
import datetime
import http.client
import unittest
from unittest import mock

from import_for_tests import ImportTestCase, make_file
from service_for_tests import SAM
from test_calendar_api import TRIP_ID

from kevincal.feeds.fetcher import PROBLEMS, FeedProblem, FetchedFile
from kevincal.feeds.holidays import HolidayChoice, list_countries, write_holidays

ADDRESS = "https://calendar.example.com/private-abc/basic.ics"

MEETING = """
UID:meeting@example.com
DTSTART:20270104T090000Z
DTEND:20270104T100000Z
SUMMARY:Meeting
BEGIN:VALARM
ACTION:DISPLAY
TRIGGER:-PT15M
END:VALARM
"""

TRAINING = """
UID:training@example.com
DTSTART;VALUE=DATE:20270104
RRULE:FREQ=DAILY;COUNT=3
SUMMARY:Training
"""

MOVED_TRAINING = """
UID:training@example.com
RECURRENCE-ID;VALUE=DATE:20270105
DTSTART;VALUE=DATE:20270107
SUMMARY:Late training
"""


class FakeFetcher:
    """Gives out a file, or raises the problem."""

    def __init__(self):
        self.content = make_file(MEETING, TRAINING, MOVED_TRAINING)
        self.problem = None
        self.seen_etags = []

    def fetch(self, _url, etag=None):
        self.seen_etags.append(etag)
        if self.problem:
            raise FeedProblem(self.problem)
        current_etag = f'"{hash(self.content)}"'
        if etag == current_etag:
            return None
        return FetchedFile(self.content, current_etag)


class SubscriptionTestCase(ImportTestCase):
    """A service whose feeds come from self.fetcher."""

    def setUp(self):
        super().setUp()
        self.fetcher = FakeFetcher()
        self.service.services.subscriber.fetcher = self.fetcher

    def subscribe(self, **fields):
        """Subscribes to ADDRESS. Returns the calendar."""
        body = {"url": ADDRESS, "colour": "rust", **fields}
        return self.call_ok("POST", "/v1/subscriptions", body, schema="Calendar")

    def list_titles(self, calendar_id):
        """Returns the titles of all that happens in a calendar."""
        return [it["title"] for it in self.list_instances(calendar_id=calendar_id)]

    def refresh(self, calendar_id):
        return self.call_ok("POST", f"/v1/subscriptions/{calendar_id}/refresh", schema="Calendar")


class SubscriptionTest(SubscriptionTestCase):
    def test_shows_the_events_of_an_address(self):
        calendar = self.subscribe(name="Club")

        self.assertEqual((calendar["name"], calendar["kind"], calendar["colour"]), ("Club", "subscription", "rust"))
        self.assertEqual(calendar["subscription"]["source"], "calendar.example.com")
        self.assertIsNone(calendar["subscription"]["problem"])
        self.assertIsNotNone(calendar["subscription"]["refreshed_at"])
        self.assertCountEqual(
            self.list_titles(calendar["id"]), ["Meeting", "Training", "Training", "Late training"])

    def test_an_address_that_can_not_be_read_makes_no_calendar(self):
        self.fetcher.problem = "nothing_there"
        status, answer = self.service.call("POST", "/v1/subscriptions", {"url": ADDRESS, "colour": "rust"})

        self.assertEqual((status, answer["error"]), (400, PROBLEMS["nothing_there"]))
        self.fetcher.problem = None
        self.fetcher.content = b"<html>Sign in</html>"
        status, answer = self.service.call("POST", "/v1/subscriptions", {"url": ADDRESS, "colour": "rust"})
        self.assertEqual((status, answer["error"]), (400, PROBLEMS["not_a_calendar"]))
        self.assertEqual(len(self.call_ok("GET", "/v1/calendars")["calendars"]), 1)

    def test_a_refresh_brings_in_what_changed_and_removes_what_is_gone(self):
        calendar_id = self.subscribe()["id"]
        cursor = self.call_ok("GET", "/v1/sync?from=2027-01-01&to=2027-02-01")["cursor"]
        self.fetcher.content = make_file(TRAINING.replace("COUNT=3", "COUNT=2"))
        self.refresh(calendar_id)

        self.assertEqual(self.list_titles(calendar_id), ["Training", "Training"])
        changes = self.call_ok(
            "GET", f"/v1/sync?cursor={cursor}&from=2027-01-01&to=2027-02-01", schema="Changes")
        # The meeting, the training and its moved day. The app forgets those
        # that are not in events.
        self.assertEqual((len(changes["event_ids"]), len(changes["events"])), (3, 1))

    def test_the_same_file_is_not_read_twice(self):
        calendar_id = self.subscribe()["id"]
        self.refresh(calendar_id)

        self.assertIsNone(self.fetcher.seen_etags[0])
        self.assertIsNotNone(self.fetcher.seen_etags[1])
        self.assertEqual(len(self.list_titles(calendar_id)), 4)

    def test_a_problem_keeps_the_events_and_is_shown(self):
        calendar_id = self.subscribe()["id"]
        self.fetcher.problem = "unreachable"

        self.assertEqual(self.refresh(calendar_id)["subscription"]["problem"], PROBLEMS["unreachable"])
        self.assertEqual(len(self.list_titles(calendar_id)), 4)
        self.fetcher.problem = None
        self.assertIsNone(self.refresh(calendar_id)["subscription"]["problem"])

    def test_someone_who_sees_no_details_can_refresh_it_too(self):
        self.fetcher.content = make_file(MEETING, TRAINING + "CLASS:PRIVATE\n")
        calendar_id = self.subscribe()["id"]
        self.call_ok("GET", "/v1/calendars", token="sam")
        for role in ("freebusy", "read"):
            with self.subTest(role=role):
                self.call_ok("PUT", f"/v1/calendars/{calendar_id}/shares", {"user_id": SAM.id, "role": role})
                self.fetcher.content += b"\r\n"
                self.call_ok("POST", f"/v1/subscriptions/{calendar_id}/refresh", token="sam")
                self.assertEqual(len(self.list_titles(calendar_id)), 4)

    def test_nobody_can_change_the_events(self):
        calendar_id = self.subscribe()["id"]
        meeting = self.get_by_title("Meeting", calendar_id)
        training = self.get_by_title("Training", calendar_id)
        change = {"base_revision": 1, "title": "Mine"}
        occurrence = f"/v1/events/{training['id']}?scope=this&at=2027-01-04"
        own_event = self.make_event()
        calls = [
            ("PATCH", f"/v1/events/{meeting['id']}", change),
            ("PATCH", occurrence, change),
            ("PATCH", f"/v1/events/{training['id']}?scope=following&at=2027-01-06", change),
            ("PATCH", f"/v1/events/{training['id']}?scope=all&at=2027-01-04", change),
            ("PATCH", f"/v1/events/{meeting['id']}", {"base_revision": 1, "calendar_id": self.calendar_id}),
            ("PATCH", f"/v1/events/{own_event['id']}", {"base_revision": 1, "calendar_id": calendar_id}),
            ("DELETE", f"/v1/events/{meeting['id']}", None),
            ("DELETE", occurrence, None),
        ]
        for method, path, body in calls:
            with self.subTest(method=method, path=path):
                status, answer = self.service.call(method, path, body)
                self.assertEqual((status, answer.get("code")), (403, "read_only"))
        self.assertEqual(len(self.list_titles(calendar_id)), 4)

    def test_events_can_not_be_put_into_it(self):
        calendar_id = self.subscribe()["id"]
        file = base64.b64encode(self.fetcher.content).decode()
        targets = [{"index": 0, "calendar_id": calendar_id}]
        self.assert_refused(403, "POST", "/v1/import", {"file": file, "targets": targets})
        event = {**self.make_event(), "id": TRIP_ID, "calendar_id": calendar_id}
        self.assert_refused(403, "POST", "/v1/events", event)

    def test_reminders_are_the_person_s_own(self):
        calendar = self.subscribe()
        self.assertEqual((calendar["reminders"], calendar["reminders_all_day"]), ([], []))
        meeting = self.get_by_title("Meeting", calendar["id"])
        self.assertIsNone(meeting["reminders"])

        self.call_ok("PATCH", f"/v1/events/{meeting['id']}", {"base_revision": 1, "reminders": [10]})
        self.fetcher.content = make_file(MEETING.replace("SUMMARY:Meeting", "SUMMARY:Big meeting"))
        self.refresh(calendar["id"])
        self.assertEqual(self.get_by_title("Big meeting", calendar["id"])["reminders"], [10])

    def test_it_can_be_the_only_one_to_go(self):
        calendar_id = self.subscribe()["id"]
        status, _answer = self.service.call("DELETE", f"/v1/calendars/{self.calendar_id}")
        self.assertEqual(status, 400)
        self.call_ok("DELETE", f"/v1/calendars/{calendar_id}")
        self.assertEqual(self.service.call("POST", f"/v1/subscriptions/{calendar_id}/refresh")[0], 404)

    def test_what_is_due_is_read_by_itself(self):
        calendar_id = self.subscribe()["id"]
        self.call_ok("PATCH", f"/v1/calendars/{calendar_id}", {"refresh_hours": 2}, schema="Calendar")
        services = self.service.services
        self.fetcher.content = make_file(MEETING)
        now = services.subscriptions.clock()

        services.subscriber.refresh_due()
        self.assertEqual(len(self.fetcher.seen_etags), 1)
        services.subscriptions.clock = lambda: now + 2 * 60 * 60 + 1
        services.subscriber.refresh_due()
        self.assertEqual(self.list_titles(calendar_id), ["Meeting"])

    def test_a_large_calendar_is_finished_later(self):
        with mock.patch("kevincal.feeds.subscriber.SECONDS_TO_WRITE", 0):
            calendar = self.subscribe()
            self.assertIsNone(calendar["subscription"]["refreshed_at"])
            self.assertLess(len(self.list_titles(calendar["id"])), 4)
        self.service.services.subscriber.refresh_due()
        self.assertEqual(len(self.list_titles(calendar["id"])), 4)

    def test_the_address_is_not_readable_in_the_store(self):
        self.subscribe()
        row = self.service.database.row("SELECT * FROM subscriptions")
        self.assertNotIn(b"private-abc", row["data"])


class HolidayTest(SubscriptionTestCase):
    def test_every_country_in_the_list_works(self):
        answer = self.call_ok("GET", "/v1/holidays", schema="HolidayCountries")
        self.assertGreater(len(answer["countries"]), 200)
        for country in answer["countries"]:
            for region in [None, *[region["code"] for region in country["regions"]][:1]]:
                content = write_holidays(HolidayChoice(country["code"], region), datetime.date(2026, 12, 25))
                self.assertIn(b"BEGIN:VEVENT", content, (country["code"], region))

    def test_subscribes_to_a_region_in_a_language(self):
        body = {"holidays": {"country": "FR", "region": "6AE", "language": "en_US"}, "colour": "green"}
        calendar = self.call_ok("POST", "/v1/subscriptions", body, schema="Calendar")

        self.assertEqual(calendar["name"], "Holidays (France, Alsace)")
        self.assertEqual(calendar["subscription"]["source"], "France, Alsace")
        # The day after Christmas is a holiday in Alsace only.
        days = self.list_instances(first_day="2026-12-25", day_after="2026-12-27", calendar_id=calendar["id"])
        self.assertEqual([(it["start"], it["all_day"], it["busy"]) for it in days],
                         [("2026-12-25", True, False), ("2026-12-26", True, False)])

    def test_refuses_what_is_not_in_the_list(self):
        for holidays in ({"country": "XX"}, {"country": "FR", "region": "XX"}, {"country": "FR", "language": "xx"}, {}):
            with self.subTest(holidays=holidays):
                body = {"holidays": holidays, "colour": "green"}
                self.assertEqual(self.service.call("POST", "/v1/subscriptions", body)[0], 400)

    def test_names_countries_and_languages_in_words(self):
        countries = {country["code"]: country for country in list_countries(2026)}
        self.assertEqual(countries["AG"]["name"], "Antigua and Barbuda")
        self.assertEqual(countries["AX"]["name"], "Åland Islands")
        self.assertEqual(countries["BR"]["languages"][0]["name"], "Português")
        for country in countries.values():
            for language in country["languages"]:
                self.assertNotEqual(language["code"], language["name"])


class SecretAddressTest(SubscriptionTestCase):
    def read(self, path):
        """Returns (status, text) of a call without a login."""
        connection = http.client.HTTPConnection("127.0.0.1", self.service.server.server_port, timeout=10)
        with contextlib.closing(connection):
            connection.request("GET", path)
            response = connection.getresponse()
            return response.status, response.read().decode()

    def make_address(self):
        path = f"/v1/calendars/{self.calendar_id}/feed"
        return self.call_ok("POST", path, schema="SecretAddress")["path"]

    def test_other_apps_can_read_a_calendar_until_it_is_reset(self):
        self.make_event(title="Dentist", reminders=[15])
        path = self.make_address()

        status, content = self.read(path)
        self.assertEqual(status, 200)
        self.assertIn("SUMMARY:Dentist", content)
        self.assertNotIn("VALARM", content)
        self.assertTrue(self.call_ok("GET", "/v1/calendars")["calendars"][0]["has_secret_address"])

        new_path = self.make_address()
        self.assertEqual(self.read(path)[0], 404)
        self.assertEqual(self.read(new_path)[0], 200)
        self.call_ok("DELETE", f"/v1/calendars/{self.calendar_id}/feed")
        self.assertEqual(self.read(new_path)[0], 404)

    def test_only_a_hash_of_it_is_in_the_store(self):
        token = self.make_address().removeprefix("/feeds/").removesuffix(".ics")
        row = self.service.database.row("SELECT * FROM feed_tokens")
        self.assertNotIn(token, str(dict(row)))

    def test_the_answer_with_it_is_not_kept(self):
        self.service.call("POST", f"/v1/calendars/{self.calendar_id}/feed", headers={"Idempotency-Key": "k"})
        [counted] = self.service.database.rows("SELECT COUNT(*) AS answers FROM answers")
        self.assertEqual(counted["answers"], 0)

    def test_nobody_else_can_make_one(self):
        self.assertEqual(self.service.call("POST", f"/v1/calendars/{self.calendar_id}/feed", token="sam")[0], 404)
        subscription_id = self.subscribe()["id"]
        self.assertEqual(self.service.call("POST", f"/v1/calendars/{subscription_id}/feed")[0], 403)


if __name__ == "__main__":
    unittest.main()
