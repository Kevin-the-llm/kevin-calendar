"""Tests for bringing in calendars from Google, through the calls."""

import io
import json
import unittest
import unittest.mock
import urllib.error
import urllib.parse

from import_for_tests import ImportTestCase, make_file

from kevincal.google.access import READ_SCOPE, TOKEN_URL, GoogleCodeExchange
from kevincal.google.client import GoogleCalendarClient
from kevincal.store import importer

TOKEN = "made-up-google-token"
FAMILY = "family123@group.calendar.google.com"

LUNCH = {
    "id": "lunch", "iCalUID": "lunch@google.com", "status": "confirmed", "summary": "Lunch, with Sam",
    "description": "Bring <b>the plans</b>", "location": "12 Rue Cler; Paris", "colorId": "11",
    "start": {"dateTime": "2027-01-15T14:00:00+01:00", "timeZone": "Europe/Paris"},
    "end": {"dateTime": "2027-01-15T15:00:00+01:00", "timeZone": "Europe/Paris"},
    "reminders": {"useDefault": False, "overrides": [{"method": "popup", "minutes": 10}]},
    "hangoutLink": "https://meet.google.com/abc-defg-hij",
}
AWAY = {
    "id": "away", "iCalUID": "away@google.com", "status": "confirmed", "summary": "Away",
    "start": {"date": "2027-03-01"}, "end": {"date": "2027-03-04"},
    "transparency": "transparent", "visibility": "private", "reminders": {"useDefault": True},
}
SYNC = {
    "id": "sync", "iCalUID": "sync@google.com", "status": "confirmed", "summary": "Sync",
    "start": {"dateTime": "2027-01-04T09:00:00+01:00", "timeZone": "Europe/Paris"},
    "end": {"dateTime": "2027-01-04T09:30:00+01:00", "timeZone": "Europe/Paris"},
    "recurrence": ["RRULE:FREQ=WEEKLY;COUNT=4"], "reminders": {"useDefault": False},
}
MOVED_SYNC = {
    "id": "sync_20270111", "iCalUID": "sync@google.com", "recurringEventId": "sync",
    "status": "confirmed", "summary": "Sync (later)",
    "originalStartTime": {"dateTime": "2027-01-11T09:00:00+01:00", "timeZone": "Europe/Paris"},
    "start": {"dateTime": "2027-01-11T14:00:00+01:00", "timeZone": "Europe/Paris"},
    "end": {"dateTime": "2027-01-11T14:30:00+01:00", "timeZone": "Europe/Paris"},
}
# Google says no more than this about a deleted occurrence.
DELETED_SYNC = {
    "id": "sync_20270118", "recurringEventId": "sync", "status": "cancelled",
    "originalStartTime": {"dateTime": "2027-01-18T09:00:00+01:00", "timeZone": "Europe/Paris"},
}
OFFICE = {
    "id": "office", "iCalUID": "office@google.com", "eventType": "workingLocation", "summary": "Office",
    "start": {"date": "2027-01-05"}, "end": {"date": "2027-01-06"},
}
BIRTHDAY = {
    "id": "birthday", "iCalUID": "birthday@google.com", "eventType": "birthday", "summary": "Mia's birthday",
    "start": {"date": "2024-02-29"}, "end": {"date": "2024-03-01"},
    "recurrence": ["RRULE:FREQ=YEARLY;BYMONTH=2;BYMONTHDAY=-1"], "transparency": "transparent",
}
ALL_EVENTS = [LUNCH, AWAY, SYNC, MOVED_SYNC, DELETED_SYNC, OFFICE]


class FakeGoogle:
    """Answers like the Google Calendar API, one event or calendar on each page."""

    def __init__(self):
        self.calendars = [
            {"id": FAMILY, "summary": "Family", "timeZone": "Europe/Paris", "backgroundColor": "#0b8043"},
            {"id": "alex@example.com", "summary": "alex@example.com", "summaryOverride": "Alex",
             "timeZone": "Europe/Paris", "primary": True},
        ]
        self.events = list(ALL_EVENTS)
        self.error = None
        self.asked_paths = []

    def open_url(self, request, timeout):
        url = urllib.parse.urlsplit(request.full_url)
        self.asked_paths.append(url.path)
        if self.error is not None:
            raise self.error
        if request.get_header("Authorization") != f"Bearer {TOKEN}":
            raise make_http_error(401, "authError")
        query = urllib.parse.parse_qs(url.query)
        items = self.calendars if url.path.endswith("/calendarList") else self.events
        place = int(query.get("pageToken", ["0"])[0])
        page = {"items": items[place:place + 1]}
        if place + 1 < len(items):
            page["nextPageToken"] = str(place + 1)
        return io.BytesIO(json.dumps(page).encode())


def make_http_error(status, reason):
    """Returns an error like Google's."""
    body = json.dumps({"error": {"errors": [{"reason": reason}]}}).encode()
    return urllib.error.HTTPError("https://www.googleapis.com", status, "", {}, io.BytesIO(body))


class FakeTokenServer:
    """Swaps codes like Google does, for the server with the right secret."""

    def __init__(self):
        self.answer = {"access_token": TOKEN, "scope": READ_SCOPE, "refresh_token": "lasting"}
        self.asked_forms = []

    def open_url(self, request, timeout):
        form = dict(urllib.parse.parse_qsl(request.data.decode(), keep_blank_values=True))
        self.asked_forms.append((request.full_url, form))
        if form["client_secret"] != "right":
            raise make_token_error("invalid_client", 401)
        if form["code"] != "code":
            raise make_token_error("invalid_grant", 400)
        return io.BytesIO(json.dumps(self.answer).encode())


def make_token_error(reason, status):
    """Returns an error like that of Google's token address."""
    body = io.BytesIO(json.dumps({"error": reason}).encode())
    return urllib.error.HTTPError(TOKEN_URL, status, "", {}, body)


class GoogleAccessTest(ImportTestCase):
    def setUp(self):
        super().setUp()
        self.token_server = FakeTokenServer()
        self.set_up_google("right")

    def set_up_google(self, secret):
        self.service.services.google_access = GoogleCodeExchange(
            "client", secret, self.token_server.open_url)

    def swap(self, code="code"):
        """Returns the status and the answer for a code."""
        return self.service.call("POST", "/v1/google/access", {"code": code})

    def test_a_code_becomes_a_token_that_reads(self):
        answer = self.call_ok("POST", "/v1/google/access", {"code": "code"}, schema="GoogleAccess")
        self.assertEqual(answer, {"access_token": TOKEN})
        self.assertEqual(self.token_server.asked_forms, [(TOKEN_URL, {
            "grant_type": "authorization_code", "code": "code", "client_id": "client",
            "client_secret": "right", "redirect_uri": ""})])

    def test_the_app_hears_the_id_but_never_the_secret(self):
        me = self.call_ok("GET", "/v1/me", schema="Me")
        self.assertEqual(me["google_client_id"], "client")
        self.assertNotIn("right", json.dumps(me))

    def test_a_server_without_the_secret_gets_no_token(self):
        self.set_up_google("guessed")
        status, answer = self.swap()
        self.assertEqual((status, answer.get("code")), (502, None))
        self.assertNotIn(TOKEN, json.dumps(answer))

    def test_a_server_without_a_client_offers_nothing(self):
        self.service.services.google_access = None
        self.assertIsNone(self.call_ok("GET", "/v1/me", schema="Me")["google_client_id"])
        self.assertEqual(self.swap()[0], 400)
        self.assertEqual(self.token_server.asked_forms, [])

    def test_a_used_code_asks_for_a_new_one(self):
        status, answer = self.swap("used")
        self.assertEqual((status, answer["code"]), (400, "google_sign_in"))

    def test_a_token_that_may_not_read_is_refused(self):
        self.token_server.answer["scope"] = "openid"
        status, answer = self.swap()
        self.assertEqual((status, answer["code"]), (400, "google_sign_in"))

    def test_an_answer_without_a_token_is_a_problem_at_google(self):
        for answer in ([], {"scope": READ_SCOPE}):
            with self.subTest(answer=answer):
                self.token_server.answer = answer
                self.assertEqual(self.swap()[1]["code"], "google_down")


class GoogleApiTest(ImportTestCase):
    def setUp(self):
        super().setUp()
        self.google = FakeGoogle()
        self.service.services.google = GoogleCalendarClient(self.google.open_url)

    def list_google_calendars(self, **more):
        answer = self.call_ok(
            "POST", "/v1/google/calendars", {"access_token": TOKEN}, schema="GoogleCalendarList", **more)
        return answer["calendars"]

    def import_google(self, **fields):
        body = {
            "access_token": TOKEN, "google_calendar_id": FAMILY, "calendar_id": self.calendar_id, **fields}
        return self.call_ok("POST", "/v1/google/import", body, schema="GoogleImportReport")

    def test_the_main_calendar_comes_first(self):
        [main, family] = self.list_google_calendars()
        self.assertEqual((main["name"], main["colour"], main["calendar_id"]), ("Alex", None, None))
        self.assertEqual((family["google_calendar_id"], family["colour"]), (FAMILY, "green"))

    def test_an_event_keeps_its_details(self):
        report = self.import_google()
        self.assertEqual((report["added"], report["total"], report["notes"]), (3, 3, []))
        lunch = self.get_by_title("Lunch, with Sam")
        self.assertEqual((lunch["start"], lunch["time_zone"]), ("2027-01-15T14:00", "Europe/Paris"))
        self.assertEqual((lunch["location"], lunch["colour"]), ("12 Rue Cler; Paris", "red"))
        self.assertEqual(lunch["reminders"], [10])
        self.assertEqual(
            lunch["description"], "Bring **the plans**")
        self.assertEqual(lunch["video_link"], "https://meet.google.com/abc-defg-hij")
        away = self.get_by_title("Away")
        self.assertEqual((away["start"], away["end"], away["all_day"]), ("2027-03-01", "2027-03-04", True))
        self.assertEqual((away["busy"], away["visibility"], away["reminders"]), (False, "private", None))

    def test_a_series_keeps_its_moved_and_deleted_days(self):
        self.import_google()
        self.assertEqual(self.list_starts("Sync"), ["2027-01-04T08:00:00Z", "2027-01-25T08:00:00Z"])
        self.assertEqual(self.list_starts("Sync (later)"), ["2027-01-11T13:00:00Z"])
        self.assertEqual(self.get_by_title("Sync")["reminders"], [])

    def test_a_birthday_stays_one(self):
        self.google.events = [BIRTHDAY]
        self.import_google()
        event = self.get_by_title("Mia's birthday")
        self.assertEqual((event["kind"], event["birth_year"]), ("birthday", None))

    def test_working_locations_stay_out(self):
        self.import_google()
        self.assertEqual(self.list_starts("Office"), [])

    def test_a_deleted_day_of_a_working_location_stays_out_too(self):
        weekly_office = {**OFFICE, "recurrence": ["RRULE:FREQ=WEEKLY;COUNT=4"]}
        deleted_office = {
            "id": "office_20270112", "recurringEventId": "office", "status": "cancelled",
            "originalStartTime": {"date": "2027-01-12"},
        }
        self.google.events = [LUNCH, weekly_office, deleted_office]
        report = self.import_google()
        self.assertEqual((report["total"], report["notes"]), (1, []))

    def test_the_second_import_changes_only_what_is_different(self):
        self.import_google()
        self.google.events = [{**LUNCH, "summary": "Dinner"}, AWAY, DELETED_SYNC, MOVED_SYNC, SYNC]
        report = self.import_google()
        self.assertEqual((report["added"], report["updated"], report["unchanged"]), (0, 1, 2))

    def test_another_order_at_google_keeps_what_the_person_changed(self):
        self.import_google()
        event = self.get_by_title("Sync")
        self.call_ok(
            "PATCH", f"/v1/events/{event['id']}?scope=all&at=2027-01-04T09:00",
            {"base_revision": event["revision"], "title": "Weekly"})
        self.google.events.reverse()
        self.import_google()
        self.get_by_title("Weekly")

    def test_an_event_deleted_between_two_calls_skips_no_other(self):
        with unittest.mock.patch.object(importer, "SECONDS_PER_CALL", 0):
            first = self.import_google()
            self.assertEqual((first["done"], first["next_event"]), (1, "lunch@google.com"))
            self.google.events.remove(AWAY)
            second = self.import_google(start_at_event=first["next_event"])
            self.assertEqual(second["next_event"], "sync@google.com")
            last = self.import_google(start_at_event=second["next_event"])
        self.assertIsNone(last["next_event"])
        self.get_by_title("Lunch, with Sam")
        self.get_by_title("Sync")

    def test_an_event_from_a_file_is_not_added_again(self):
        self.import_file(make_file(
            "UID:away@google.com\nSUMMARY:Away\nDTSTART;VALUE=DATE:20270301\nDTEND;VALUE=DATE:20270304"))
        self.google.events = [AWAY]
        self.assertEqual(self.import_google()["added"], 0)

    def test_the_next_import_knows_where_a_calendar_went(self):
        self.import_google()
        self.call_ok("PATCH", f"/v1/calendars/{self.calendar_id}", {"name": "Home"}, schema="Calendar")
        [main, family] = self.list_google_calendars()
        self.assertEqual((main["calendar_id"], family["calendar_id"]), (None, self.calendar_id))
        [_main, sams_family] = self.list_google_calendars(token="sam")
        self.assertIsNone(sams_family["calendar_id"])

    def test_a_deleted_calendar_is_forgotten(self):
        copy_id = self.make_calendar()
        self.import_google(calendar_id=copy_id)
        self.call_ok("DELETE", f"/v1/calendars/{copy_id}")
        self.assertIsNone(self.list_google_calendars()[1]["calendar_id"])

    def test_a_refused_token_asks_for_a_new_one(self):
        for error in (make_http_error(401, "authError"), make_http_error(403, "insufficientPermissions")):
            with self.subTest(status=error.code):
                self.google.error = error
                self.assert_google_problem(400, "google_sign_in")

    def test_a_problem_at_google_is_not_a_refusal(self):
        errors = (make_http_error(403, "rateLimitExceeded"), make_http_error(500, "backendError"), TimeoutError())
        for error in errors:
            with self.subTest(error=error):
                self.google.error = error
                self.assert_google_problem(502, "google_down")

    def assert_google_problem(self, wanted_status, wanted_code):
        status, answer = self.service.call("POST", "/v1/google/calendars", {"access_token": TOKEN})
        self.assertEqual((status, answer["code"]), (wanted_status, wanted_code))
        self.assertNotIn(TOKEN, json.dumps(answer))

    def test_a_slow_google_leaves_time_for_the_importer(self):
        now = 0
        timeouts = []

        def answer_slowly(request, timeout):
            nonlocal now
            timeouts.append(timeout)
            now += 12
            return self.google.open_url(request, timeout)

        self.service.services.google = GoogleCalendarClient(answer_slowly, clock=lambda: now)
        body = {"access_token": TOKEN, "google_calendar_id": FAMILY, "calendar_id": self.calendar_id}
        status, _answer = self.service.call("POST", "/v1/google/import", body)
        self.assertEqual(status, 502)
        self.assertEqual(timeouts, [15, 15, 6])

    def test_google_is_not_asked_for_a_calendar_of_someone_else(self):
        body = {"access_token": TOKEN, "google_calendar_id": FAMILY, "calendar_id": self.calendar_id}
        status, _answer = self.service.call("POST", "/v1/google/import", body, token="sam")
        self.assertEqual(status, 404)
        self.assertEqual(self.google.asked_paths, [])

    def test_a_token_that_does_not_fit_in_a_header_is_refused(self):
        for token in ("", "two words", "a\r\nHost: b", "a" * 4097, None):
            with self.subTest(token=token):
                status, _answer = self.service.call("POST", "/v1/google/calendars", {"access_token": token})
                self.assertEqual(status, 400)


if __name__ == "__main__":
    unittest.main()
