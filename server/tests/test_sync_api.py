"""Tests for the calls that keep an app up to date, and for safe retries."""

import http.client
import time
import unittest
from concurrent.futures import ThreadPoolExecutor

from kevincal.store import changes
from service_for_tests import run_housekeeping
from test_calendar_api import LUNCH_ID, TRIP_ID, CalendarApiTestCase

EVENT_PATH = f"/v1/events/{LUNCH_ID}"
DAYS = "from=2026-01-01&to=2028-01-01"


class SyncTestCase(CalendarApiTestCase):
    """An app that has seen everything until now."""

    def setUp(self):
        super().setUp()
        self.make_event()
        self.cursor = self.sync(None)["cursor"]

    def sync(self, cursor, token="alex"):
        path = f"/v1/sync?{DAYS}"
        if cursor is not None:
            path += f"&cursor={cursor}"
        return self.call_ok("GET", path, schema="Changes", token=token)

    def sync_again(self):
        """Asks what is new since the last time."""
        answer = self.sync(self.cursor)
        self.cursor = answer["cursor"]
        self.assertFalse(answer["reset"])
        return answer


class SyncTest(SyncTestCase):
    def test_the_first_time_the_app_starts_from_nothing(self):
        answer = self.sync(None)
        self.assertTrue(answer["reset"])
        self.assertEqual(answer["event_ids"], [])
        self.assertEqual([calendar["name"] for calendar in answer["calendars"]], ["Personal"])

    def test_nothing_new(self):
        self.assertEqual(self.sync_again()["event_ids"], [])

    def test_a_changed_event_comes_with_its_times(self):
        self.make_event(TRIP_ID, title="Trip")
        self.call_ok("PATCH", EVENT_PATH, {"base_revision": 1, "title": "Brunch"})
        answer = self.sync_again()
        self.assertEqual(set(answer["event_ids"]), {LUNCH_ID, TRIP_ID})
        self.assertEqual({event["title"] for event in answer["events"]}, {"Brunch", "Trip"})
        self.assertEqual({instance["title"] for instance in answer["instances"]}, {"Brunch", "Trip"})
        self.assertEqual(self.sync_again()["event_ids"], [])

    def test_a_deleted_event_has_no_times(self):
        self.call_ok("DELETE", EVENT_PATH)
        answer = self.sync_again()
        self.assertEqual((answer["event_ids"], answer["events"], answer["instances"]), ([LUNCH_ID], [], []))

    def test_an_occurrence_that_changed_brings_its_series(self):
        self.call_ok("PATCH", EVENT_PATH, {"base_revision": 1, "rrule": "FREQ=DAILY;COUNT=3"})
        self.sync_again()
        changed = self.call_ok(
            "PATCH", f"{EVENT_PATH}?scope=this&at=2026-12-27T12:30", {"base_revision": 2, "title": "Late"})
        answer = self.sync_again()
        self.assertEqual(set(answer["event_ids"]), {LUNCH_ID, changed["id"]})
        self.assertEqual([instance["title"] for instance in answer["instances"]], ["Lunch", "Late", "Lunch"])

    def test_settings_and_calendars_come_every_time(self):
        self.call_ok("PUT", "/v1/settings", {"theme": "dark"})
        self.call_ok("POST", "/v1/calendars", {"name": "Family", "colour": "teal"})
        cursor = self.cursor
        answer = self.sync_again()
        self.assertGreater(int(answer["cursor"]), int(cursor))
        self.assertEqual(answer["settings"]["theme"], "dark")
        self.assertEqual(len(answer["calendars"]), 2)

    def test_nobody_hears_of_someone_elses_events(self):
        answer = self.sync(self.sync(None, token="sam")["cursor"], token="sam")
        self.assertEqual(answer["event_ids"], [])
        self.make_event(TRIP_ID)
        self.assertEqual(self.sync(answer["cursor"], token="sam")["event_ids"], [])

    def test_a_cursor_that_does_not_fit_starts_again(self):
        self.assertTrue(self.sync(int(self.cursor) + 100)["reset"])
        change_store = self.service.services.changes
        change_store.clock = lambda: 4_000_000_000
        run_housekeeping(self.service)
        self.assertFalse(self.sync(self.cursor)["reset"])
        self.assertTrue(self.sync(0)["reset"])

    def test_too_many_changes_start_again(self):
        old_limit = changes.MOST_CHANGES
        self.addCleanup(setattr, changes, "MOST_CHANGES", old_limit)
        changes.MOST_CHANGES = 0
        self.make_event(TRIP_ID)
        self.assertTrue(self.sync(self.cursor)["reset"])

    def test_wrong_values_are_refused(self):
        for query in (f"{DAYS}&cursor=x", f"{DAYS}&cursor=-1", "from=2020-01-01&to=2028-01-01", ""):
            with self.subTest(query=query):
                self.assert_refused(400, "GET", f"/v1/sync?{query}")


class LiveTest(SyncTestCase):
    def open_live(self, last_event_id=None, token="alex"):
        """Opens a live connection. Returns its answer."""
        headers = {"Authorization": "Bearer " + token}
        if last_event_id is not None:
            headers["Last-Event-ID"] = str(last_event_id)
        connection = http.client.HTTPConnection("127.0.0.1", self.service.server.server_port, timeout=10)
        connection.request("GET", "/v1/live", headers=headers)
        response = connection.getresponse()
        # Closing both ends the server's thread at its next write.
        self.addCleanup(response.close)
        self.addCleanup(connection.close)
        return response

    def read_event(self, response):
        """Returns the lines of the next event."""
        lines = []
        while line := response.readline().decode().strip():
            lines.append(line)
        return lines

    def test_a_change_is_told_at_once(self):
        response = self.open_live(self.cursor)
        self.assertEqual(response.getheader("Content-Type"), "text/event-stream")
        self.make_event(TRIP_ID)
        [event_id, kind, data] = self.read_event(response)
        self.assertEqual((kind, data), ("event: changed", "data: {}"))
        self.assertEqual(event_id, f"id: {self.sync_again()['cursor']}")

    def test_what_was_missed_comes_first(self):
        self.make_event(TRIP_ID)
        self.assertEqual(self.read_event(self.open_live(self.cursor))[1], "event: changed")

    def test_other_people_are_not_told(self):
        self.service.services.keepalive_seconds = 0.2
        response = self.open_live(token="sam")
        self.make_event(TRIP_ID)
        self.assertEqual(self.read_event(response), [": still here"])

    def test_a_revoked_login_ends_the_connection(self):
        self.service.services.keepalive_seconds = 0.05
        response = self.open_live()
        del self.service.auth.people_by_token["alex"]
        self.assertLess(response.read().count(b"still here"), 10)

    def test_one_person_can_not_take_all_connections(self):
        for _number in range(10):
            self.assertEqual(self.open_live().status, 200)
        self.assertEqual(self.open_live().status, 503)
        self.assertEqual(self.open_live(token="sam").status, 200)


class RetryTest(SyncTestCase):
    def call_with_key(self, key, method, path, body=None, token="alex"):
        return self.service.call(method, path, body, token=token, headers={"Idempotency-Key": key})

    def test_a_write_that_is_sent_again_gets_the_first_answer(self):
        rule_change = {"base_revision": 1, "rrule": "FREQ=DAILY;COUNT=5"}
        self.call_ok("PATCH", EVENT_PATH, rule_change)
        path = f"{EVENT_PATH}?scope=following&at=2026-12-28T12:30"
        body = {"base_revision": 2, "title": "Brunch"}
        first_answer = self.call_with_key("k1", "PATCH", path, body)
        self.assertEqual(first_answer[0], 200)
        self.assertEqual(self.call_with_key("k1", "PATCH", path, body), first_answer)
        self.assertEqual(
            self.list_titles("2026-12-26", "2027-01-10"), ["Lunch", "Lunch", "Brunch", "Brunch", "Brunch"])

    def test_a_write_that_is_sent_again_waits_for_the_first(self):
        body = {"base_revision": 1, "title": "Brunch"}
        with ThreadPoolExecutor() as pool, self.service.database.transaction():
            # Both wait here, as if a third write took long.
            calls = [pool.submit(self.call_with_key, "k1", "PATCH", EVENT_PATH, body) for _try in range(2)]
            time.sleep(0.2)
        first_answer, second_answer = [call.result() for call in calls]
        self.assertEqual(first_answer[0], 200)
        self.assertEqual(second_answer, first_answer)

    def test_a_refused_write_is_tried_anew(self):
        body = {"base_revision": 1, "title": ""}
        self.assertEqual(self.call_with_key("k1", "PATCH", EVENT_PATH, {**body, "start": "x"})[0], 400)
        self.assertEqual(self.call_with_key("k1", "PATCH", EVENT_PATH, body)[0], 200)

    def test_a_key_belongs_to_one_write(self):
        for revision, title in ((1, "Brunch"), (2, "Dinner")):
            body = {"base_revision": revision, "title": title}
            status, event = self.call_with_key("k1", "PATCH", EVENT_PATH, body)
            self.assertEqual((status, event["title"]), (200, title))

    def test_a_key_belongs_to_one_person(self):
        self.assertEqual(self.call_with_key("k1", "DELETE", EVENT_PATH)[0], 200)
        self.assertEqual(self.call_with_key("k1", "DELETE", EVENT_PATH, token="sam")[0], 404)

    def test_answers_are_forgotten_after_a_week(self):
        self.call_with_key("k1", "DELETE", EVENT_PATH)
        self.service.services.answers.clock = lambda: 4_000_000_000
        run_housekeeping(self.service)
        self.assertIsNone(self.service.database.row("SELECT 1 FROM answers"))

    def test_a_strange_key_is_refused(self):
        self.assertEqual(self.call_with_key("k" * 101, "DELETE", EVENT_PATH)[0], 400)


if __name__ == "__main__":
    unittest.main()
