"""Tests for what Kevin's inbox gets of a calendar, and for the switch."""

import datetime
import io
import json
import unittest
import urllib.error
import urllib.parse

from service_for_tests import SAM
from test_calendar_api import LUNCH_ID, TRIP_ID, CalendarApiTestCase

from kevincal.memory.inbox import Inbox

NOW = datetime.datetime(2026, 12, 25, 11, tzinfo=datetime.UTC)
MEMORY_PATH = "/v1/kevin/memory"
URL = "https://inbox.example.com"
ALEX_ADDRESS = "alex@example.com"


class Answer(io.BytesIO):
    """What urllib gives for a call that worked."""

    status = 200


class FakeInbox:
    """Answers like the inbox of kevin-server, for each person."""

    def __init__(self):
        self.people_with_memory = {ALEX_ADDRESS}
        self.items = []
        self.failing_status = None

    def __call__(self, request, timeout):
        if self.failing_status is not None:
            raise urllib.error.HTTPError(request.full_url, self.failing_status, "", {}, io.BytesIO())
        address = request.get_header("X-user-email")
        body = json.loads(request.data) if request.data else None
        path = request.full_url.removeprefix(URL)
        if path == "/api/items":
            return self._answer({"result": self._take(address, body)})
        if body is not None and body["on"]:
            self.people_with_memory.add(address)
        elif body is not None:
            self.people_with_memory.discard(address)
        return self._answer({"calendar": address in self.people_with_memory, "text": False})

    def _take(self, address, item):
        if address not in self.people_with_memory:
            return "off"
        self.items.append({"person": address, **item})
        return "kept"

    def _answer(self, answer):
        return Answer(json.dumps(answer).encode())


class MemoryTestCase(CalendarApiTestCase):
    def setUp(self):
        super().setUp()
        self.fake_inbox = FakeInbox()
        self.reporter = self.service.services.plan_reporter
        self.reporter.inbox = Inbox(URL, "s3cret", self.fake_inbox)
        self.now = NOW
        self.reporter.clock = lambda: self.now

    def report(self):
        """Looks at the plans once. Returns what the inbox got."""
        self.fake_inbox.items = []
        self.reporter.report_all()
        return self.fake_inbox.items

    def report_texts(self):
        return [item["text"] for item in self.report()]


class ReportTest(MemoryTestCase):
    def test_sends_a_plan_once(self):
        self.make_event(title="Camping", location="Lake", description="With Sam")
        self.assertEqual(self.report(), [{
            "person": ALEX_ADDRESS,
            "source": "calendar",
            "source_id": LUNCH_ID,
            "change": "new",
            "written_by": "person",
            "text": "Camping\nPlace: Lake\nWith Sam",
            "sent_at": NOW.isoformat(),
            "starts_at": "2026-12-26T11:30:00Z",
            "ends_at": "2026-12-26T13:30:00Z",
        }])
        self.assertEqual(self.report(), [])

    def test_sends_changes_and_deletes(self):
        event = self.make_event()
        self.report()
        self.call_ok("PATCH", f"/v1/events/{LUNCH_ID}",
                     {"base_revision": event["revision"], "title": "Brunch"})
        [item] = self.report()
        self.assertEqual((item["change"], item["text"]), ("changed", "Brunch"))
        self.service.call("DELETE", f"/v1/events/{LUNCH_ID}")
        self.assertEqual(self.report(), [{
            "person": ALEX_ADDRESS, "source": "calendar", "source_id": LUNCH_ID, "change": "deleted"}])
        self.assertEqual(self.report(), [])

    def test_leaves_out_the_past_and_the_far_future(self):
        self.make_event(start="2026-12-24T12:00", end="2026-12-24T13:00")
        self.make_event(TRIP_ID, start="2027-05-04T12:00", end="2027-05-04T13:00")
        self.assertEqual(self.report(), [])
        self.now = datetime.datetime(2027, 4, 1, tzinfo=datetime.UTC)
        self.assertEqual([item["source_id"] for item in self.report()], [TRIP_ID])

    def test_a_plan_that_is_over_is_not_taken_back(self):
        self.make_event()
        self.report()
        self.now += datetime.timedelta(days=3)
        self.assertEqual(self.report(), [])

    def test_a_whole_day_starts_at_midnight(self):
        self.make_event(all_day=True, start="2026-12-27", end="2026-12-28", time_zone=None)
        [item] = self.report()
        self.assertEqual((item["starts_at"], item["ends_at"]),
                         ("2026-12-26T23:00:00Z", "2026-12-27T23:00:00Z"))

    def test_sends_the_next_time_of_a_series(self):
        self.make_event(rrule="FREQ=WEEKLY")
        self.assertEqual([item["starts_at"] for item in self.report()], ["2026-12-26T11:30:00Z"])
        self.now += datetime.timedelta(days=2)
        [item] = self.report()
        self.assertEqual((item["source_id"], item["starts_at"]), (LUNCH_ID, "2027-01-02T11:30:00Z"))

    def test_leaves_out_routines(self):
        self.make_event(rrule="FREQ=DAILY")
        self.assertEqual(self.report(), [])

    def test_leaves_out_calendars_that_others_only_show(self):
        self.make_event()
        self.fake_inbox.people_with_memory = {SAM.id.removeprefix("u_")}
        self.list_calendars(token="sam")
        shares_path = f"/v1/calendars/{self.calendar_id}/shares"
        self.call_ok("PUT", shares_path, {"user_id": SAM.id, "role": "read"})
        self.assertEqual(self.report(), [])
        self.call_ok("PUT", shares_path, {"user_id": SAM.id, "role": "write"})
        [item] = self.report()
        self.assertEqual((item["person"], item["written_by"]), ("sam@example.com", "others"))

    def share_with_sam(self, role):
        """Gives Sam a role in Alex's calendar. None takes Sam off it."""
        self.list_calendars(token="sam")
        self.call_ok("PUT", f"/v1/calendars/{self.calendar_id}/shares",
                     {"user_id": SAM.id, "role": role})

    def test_leaves_out_private_events_of_others(self):
        self.make_event(visibility="private")
        self.fake_inbox.people_with_memory = {SAM.id.removeprefix("u_")}
        for role in ("write", "manage"):
            with self.subTest(role=role):
                self.share_with_sam(role)
                self.assertEqual(self.report(), [])

    def test_the_words_of_someone_who_left_stay_theirs(self):
        self.share_with_sam("write")
        self.make_event(token="sam")
        self.share_with_sam(None)
        self.assertEqual([item["written_by"] for item in self.report()], ["others"])

    def test_one_change_by_someone_else_makes_an_event_shared_words(self):
        event = self.make_event()
        self.share_with_sam("write")
        self.assertEqual([item["written_by"] for item in self.report()], ["person"])
        self.call_ok("PATCH", f"/v1/events/{LUNCH_ID}",
                     {"base_revision": event["revision"], "title": "Brunch"}, token="sam")
        self.share_with_sam(None)
        self.assertEqual([item["written_by"] for item in self.report()], ["others"])

    def test_a_copy_of_somebody_elses_series_is_not_a_persons_own_words(self):
        self.share_with_sam("write")
        series = self.make_event(token="sam", rrule="FREQ=WEEKLY")
        self.call_ok("PATCH", f"/v1/events/{LUNCH_ID}?scope=this&at={series['start']}",
                     {"base_revision": series["revision"], "location": "Home"})
        self.share_with_sam(None)
        self.assertEqual([item["written_by"] for item in self.report()], ["others"])

    def test_sends_nothing_while_the_memory_or_kevin_is_off(self):
        self.make_event()
        self.fake_inbox.people_with_memory = set()
        self.assertEqual(self.report(), [])
        self.fake_inbox.people_with_memory = {ALEX_ADDRESS}
        self.call_ok("PUT", "/v1/settings", {"kevin": False})
        self.assertEqual(self.report(), [])
        self.call_ok("PUT", "/v1/settings", {"kevin": True})
        self.assertEqual(self.report_texts(), ["Lunch"])

    def test_tries_again_when_the_inbox_was_away(self):
        self.make_event()
        self.fake_inbox.failing_status = 429
        self.assertEqual(self.report(), [])
        self.fake_inbox.failing_status = None
        self.assertEqual(self.report_texts(), ["Lunch"])

    def test_keeps_no_words(self):
        self.make_event(title="Surprise party")
        self.report()
        [row] = self.service.database.rows("SELECT * FROM reported_plans")
        self.assertNotIn("urprise", " ".join(row))



MEMORY_IS_OFF = {"access": "off", "plans": []}


class ServicePlansTest(MemoryTestCase):
    PATH = "/v1/service/plans?day=2026-12-26"

    def ask(self, secret="s3cret", address=ALEX_ADDRESS, path=PATH):
        """Asks like Kevin's morning summary does."""
        headers = {"X-MCP-Secret": secret, "X-User-Email": address}
        return self.service.call("GET", path, token=None, headers=headers)

    def test_gives_what_starts_on_that_day(self):
        self.make_event(rrule="FREQ=DAILY")
        self.make_event(TRIP_ID, title="Fair", all_day=True, start="2026-12-26",
                        end="2026-12-27", time_zone=None)
        status, answer = self.ask()
        self.assertEqual(status, 200)
        self.assert_matches_schema(answer, "ServicePlans")
        self.assertCountEqual(answer["plans"], [
            {"title": "Lunch", "start": "2026-12-26T11:30:00Z"},
            {"title": "Fair", "start": "2026-12-26"}])

    def test_gives_nothing_while_the_memory_is_off(self):
        self.make_event()
        self.fake_inbox.people_with_memory = set()
        self.assertEqual(self.ask(), (200, MEMORY_IS_OFF))

    def test_gives_nothing_of_a_stranger(self):
        self.fake_inbox.people_with_memory = {"stranger@example.com"}
        self.assertEqual(self.ask(address="stranger@example.com"),
                         (200, {"access": "no_calendar", "plans": []}))

    def test_a_calendar_that_someone_only_shows_stays_out(self):
        self.make_event()
        self.list_calendars(token="sam")
        self.call_ok("PUT", f"/v1/calendars/{self.calendar_id}/shares",
                     {"user_id": SAM.id, "role": "read"})
        address = SAM.id.removeprefix("u_")
        self.fake_inbox.people_with_memory = {address}
        self.assertEqual(self.ask(address=address), (200, {"access": "on", "plans": []}))

    def test_leaves_out_private_events_of_others(self):
        self.list_calendars(token="sam")
        self.call_ok("PUT", f"/v1/calendars/{self.calendar_id}/shares",
                     {"user_id": SAM.id, "role": "write"})
        self.make_event(rrule="FREQ=DAILY", visibility="private", token="sam")
        self.make_event(TRIP_ID, title="Fair", rrule="FREQ=DAILY", visibility="private")
        titles = [plan["title"] for plan in self.ask()[1]["plans"]]
        self.assertEqual(titles, ["Fair"])

    def test_refuses_a_wrong_secret_and_a_login(self):
        self.assertEqual(self.ask(secret="wrong")[0], 401)
        self.assertEqual(self.ask(secret="")[0], 401)
        self.assertEqual(self.service.call("GET", self.PATH)[0], 401)

    def test_needs_an_inbox_and_a_day(self):
        self.assertEqual(self.ask(path="/v1/service/plans")[0], 400)
        self.reporter.inbox = None
        self.assertEqual(self.ask()[0], 404)


class ServiceSearchTest(MemoryTestCase):
    def search(self, words, address=ALEX_ADDRESS, secret="s3cret"):
        """Asks like Kevin's chat does."""
        headers = {"X-MCP-Secret": secret, "X-User-Email": address}
        path = "/v1/service/search?" + urllib.parse.urlencode({"q": words})
        return self.service.call("GET", path, token=None, headers=headers)

    def find_titles(self, words, address=ALEX_ADDRESS):
        status, answer = self.search(words, address)
        self.assertEqual(status, 200)
        self.assert_matches_schema(answer, "ServicePlans")
        return [plan["title"] for plan in answer["plans"]]

    def test_finds_the_next_time_and_the_last_time(self):
        self.make_event(rrule="FREQ=YEARLY")
        self.now = NOW + datetime.timedelta(days=100)
        starts = [plan["start"][:4] for plan in self.search("lunch")[1]["plans"]]
        self.assertEqual(starts, ["2027", "2026"])

    def test_finds_any_of_the_words_when_no_event_has_all(self):
        self.make_event(title="Dentist")
        self.make_event(TRIP_ID, title="Fair")
        self.assertEqual(self.find_titles("my dentist appointment"), ["Dentist"])
        self.assertEqual(self.find_titles("plumber"), [])

    def test_an_event_that_stays_out_does_not_hide_another(self):
        self.list_calendars(token="sam")
        self.call_ok("PUT", f"/v1/calendars/{self.calendar_id}/shares",
                     {"user_id": SAM.id, "role": "write"})
        self.make_event(title="Dentist appointment", visibility="private", token="sam")
        self.make_event(TRIP_ID, title="Dentist")
        self.assertEqual(self.find_titles("dentist appointment"), ["Dentist"])

    def test_says_when_the_memory_or_kevin_is_off(self):
        self.make_event()
        self.call_ok("PUT", "/v1/settings", {"kevin": False})
        self.assertEqual(self.search("lunch"), (200, MEMORY_IS_OFF))
        self.call_ok("PUT", "/v1/settings", {"kevin": True})
        self.assertEqual(self.find_titles("lunch"), ["Lunch"])
        self.fake_inbox.people_with_memory = set()
        self.assertEqual(self.search("lunch"), (200, MEMORY_IS_OFF))

    def test_finds_only_what_the_person_may_tell_kevin(self):
        self.make_event()
        self.list_calendars(token="sam")
        address = SAM.id.removeprefix("u_")
        self.fake_inbox.people_with_memory.add(address)
        self.assertEqual(self.find_titles("lunch", address), [])
        self.call_ok("PUT", f"/v1/calendars/{self.calendar_id}/shares",
                     {"user_id": SAM.id, "role": "read"})
        self.assertEqual(self.find_titles("lunch", address), [])
        self.call_ok("PUT", f"/v1/calendars/{self.calendar_id}/shares",
                     {"user_id": SAM.id, "role": "write"})
        self.assertEqual(self.find_titles("lunch", address), ["Lunch"])
        self.make_event(TRIP_ID, title="Surprise", visibility="private")
        self.assertEqual(self.find_titles("surprise", address), [])

    def test_needs_the_secret_an_inbox_and_words(self):
        self.assertEqual(self.search("lunch", secret="wrong")[0], 401)
        self.assertEqual(self.service.call("GET", "/v1/service/search?q=lunch")[0], 401)
        headers = {"X-MCP-Secret": "s3cret", "X-User-Email": ALEX_ADDRESS}
        status = self.service.call("GET", "/v1/service/search", token=None, headers=headers)[0]
        self.assertEqual(status, 400)
        self.fake_inbox.failing_status = 500
        self.assertEqual(self.search("lunch")[0], 503)
        self.reporter.inbox = None
        self.assertEqual(self.search("lunch")[0], 404)


class SwitchTest(MemoryTestCase):
    def test_turns_the_memory_on_and_off(self):
        self.make_event()
        self.fake_inbox.people_with_memory = set()
        self.assertEqual(self.call_ok("GET", MEMORY_PATH, schema="KevinMemory"),
                         {"available": True, "on": False})
        self.report()
        self.assertTrue(self.call_ok("PUT", MEMORY_PATH, {"on": True}, schema="KevinMemory")["on"])
        self.assertEqual(self.report_texts(), ["Lunch"])
        self.assertFalse(self.call_ok("PUT", MEMORY_PATH, {"on": False}, schema="KevinMemory")["on"])
        self.assertEqual(self.report(), [])
        self.call_ok("PUT", MEMORY_PATH, {"on": True})
        self.assertEqual(self.report_texts(), ["Lunch"])

    def test_a_shared_login_can_not_have_it(self):
        self.fake_inbox.failing_status = 403
        answer = self.assert_refused(403, "PUT", MEMORY_PATH, {"on": True})
        self.assertEqual(answer["code"], "shared_login")

    def test_says_so_when_the_inbox_is_away(self):
        self.fake_inbox.failing_status = 502
        for method, body in (("GET", None), ("PUT", {"on": True})):
            answer = self.assert_refused(503, method, MEMORY_PATH, body)
            self.assertEqual(answer["code"], "kevin_busy")

    def test_a_server_without_an_inbox(self):
        self.reporter.inbox = None
        self.assertEqual(self.call_ok("GET", MEMORY_PATH, schema="KevinMemory"),
                         {"available": False, "on": False})
        self.assert_refused(404, "PUT", MEMORY_PATH, {"on": True})

    def test_refuses_wrong_requests(self):
        for body in ({}, {"on": 1}, {"on": None}):
            with self.subTest(body=body):
                self.assert_refused(400, "PUT", MEMORY_PATH, body)


if __name__ == "__main__":
    unittest.main()
