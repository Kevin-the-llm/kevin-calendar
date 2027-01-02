"""Tests for CalDAV, with requests like those of Apple Calendar, DAVx5 and
Thunderbird."""

import base64
import unittest

from dav_for_tests import (
    CLUB,
    CLUB_LATER,
    DINNER,
    NAMESPACES,
    DavTestCase,
    make_object,
    make_xml,
)
from service_for_tests import run_housekeeping
from test_calendar_api import LUNCH_ID

LUNCH_NAME = f"{LUNCH_ID}.ics"


class SignInTest(DavTestCase):
    def test_only_an_app_password_opens_it(self):
        self.assertEqual(self.dav("PROPFIND", "/dav/", Depth="0").status, 207)
        wrong_logins = ("alex@example.com:abcd", "sam@example.com:" + self.read_password(), "x")
        for login in wrong_logins:
            with self.subTest(login=login):
                self.passwords["wrong"] = base64.b64encode(login.encode()).decode()
                answer = self.dav("PROPFIND", "/dav/", token="wrong")
                self.assertEqual(answer.status, 401)
                self.assertIn("Basic", answer.headers["WWW-Authenticate"])
        self.assertEqual(self.dav("PROPFIND", "/dav/", token=None).status, 401)
        self.assertEqual(self.dav("GET", self.folder + "x.ics", token=None, Authorization="Bearer alex").status, 401)

    def read_password(self):
        return base64.b64decode(self.passwords["alex"]).decode().partition(":")[2]

    def test_an_app_password_does_not_open_the_api(self):
        status, _answer = self.service.call("GET", "/v1/me", token=self.read_password())
        self.assertEqual(status, 401)

    def test_capitals_and_missing_dashes_do_not_matter(self):
        login = "Alex@example.com:" + self.read_password().replace("-", "").upper()
        self.passwords["typed"] = base64.b64encode(login.encode()).decode()
        self.assertEqual(self.dav("PROPFIND", "/dav/", token="typed").status, 207)

    def test_a_password_says_when_it_was_used_and_can_be_removed(self):
        [app_password] = self.list_passwords()
        self.assertEqual((app_password["name"], app_password["last_used_at"]), ("Phone", None))
        self.dav("PROPFIND", "/dav/")
        self.assertIsNotNone(self.list_passwords()[0]["last_used_at"])
        path = f"/v1/app-passwords/{app_password['id']}"
        self.assert_refused(404, "DELETE", path, token="sam")
        self.call_ok("DELETE", path)
        self.assertEqual(self.list_passwords(), [])
        self.assertEqual(self.dav("PROPFIND", "/dav/").status, 401)

    def list_passwords(self):
        return self.call_ok("GET", "/v1/app-passwords", schema="AppPasswordList")["app_passwords"]

    def test_someone_who_is_no_longer_an_owner_is_out(self):
        del self.service.auth.people_by_token["alex"]
        self.assertEqual(self.dav("PROPFIND", "/dav/").status, 401)


class DiscoveryTest(DavTestCase):
    def find(self, path, tag):
        """Returns the address in a property, as an app follows it."""
        body = make_xml("d:propfind", f"<d:prop><{tag}/></d:prop>")
        [element] = self.dav("PROPFIND", path, body, Depth="0").by_path().values()
        return element.findtext(f".//{tag}/d:href", namespaces=NAMESPACES)

    def test_an_app_finds_the_calendars_from_the_server_name(self):
        start = self.dav("PROPFIND", "/.well-known/caldav", token=None)
        self.assertEqual((start.status, start.headers["Location"]), (301, "/dav/"))
        start = self.dav(
            "PROPFIND", "/.well-known/caldav", token=None, Host="calendar.example.com", X_Forwarded_Proto="https")
        self.assertEqual(start.headers["Location"], "https://calendar.example.com/dav/")
        principal = self.find("/dav/", "d:current-user-principal")
        home = self.find(principal, "cal:calendar-home-set")
        answer = self.dav("PROPFIND", home, Depth="1")
        calendar = answer.by_path()[self.folder]
        self.assertEqual(calendar.findtext(".//d:displayname", namespaces=NAMESPACES), "Personal")
        self.assertEqual(calendar.findtext(".//ic:calendar-color", namespaces=NAMESPACES), "#3D4C9EFF")
        self.assertIsNotNone(calendar.find(".//d:resourcetype/cal:calendar", NAMESPACES))

    def test_options_say_that_this_is_caldav(self):
        answer = self.dav("OPTIONS", self.folder)
        self.assertEqual(answer.status, 200)
        self.assertIn("calendar-access", answer.headers["DAV"])
        self.assertIn("REPORT", answer.headers["Allow"])

    def test_a_property_that_is_not_there_is_named(self):
        body = make_xml("d:propfind", "<d:prop><d:getetag/><d:quota-used-bytes/></d:prop>")
        self.make_event()
        answer = self.dav("PROPFIND", self.folder + LUNCH_NAME, body, Depth="0")
        statuses = [element.text for element in answer.xml().iter("{DAV:}status")]
        self.assertEqual(statuses, ["HTTP/1.1 200 OK", "HTTP/1.1 404 Not Found"])

    def test_bad_xml_is_refused(self):
        bomb = b'<!DOCTYPE x [<!ENTITY a "aaaa">]><propfind xmlns="DAV:"><prop>&a;</prop></propfind>'
        for body in (b"<not", bomb):
            self.assertEqual(self.dav("PROPFIND", self.folder, body, Depth="0").status, 400)

    def test_a_folder_without_its_last_slash_works_too(self):
        self.assertEqual(self.dav("PROPFIND", self.folder.rstrip("/"), Depth="1").status, 207)

    def test_a_calendar_can_not_be_changed_or_deleted(self):
        body = make_xml("d:propertyupdate", "<d:set><d:prop><d:displayname>X</d:displayname></d:prop></d:set>")
        self.assertIn(b"403 Forbidden", self.dav("PROPPATCH", self.folder, body).content)
        self.assertEqual(self.dav("DELETE", self.folder).status, 405)
        self.assertEqual(self.list_calendars()[0]["name"], "Personal")


class ReadTest(DavTestCase):
    def test_an_event_of_the_app_has_a_file(self):
        self.make_event(description="Bring\x0b cake", reminders=[10])
        content, _etag = self.read(LUNCH_NAME)
        self.assertIn("SUMMARY:Lunch\r\n", content)
        self.assertIn("DTSTART;TZID=Europe/Paris:20261226T123000", content)
        self.assertIn("TRIGGER:-PT10M", content)
        self.assertNotIn("X-KEVIN-REMINDERS", content)
        body = make_xml("cal:calendar-multiget", (
            "<d:prop><d:getetag/><cal:calendar-data/></d:prop>"
            f"<d:href>{self.folder}{LUNCH_NAME}</d:href><d:href>{self.folder}no.ics</d:href>"))
        answer = self.dav("REPORT", self.folder, body).by_path()
        self.assertIn("SUMMARY:Lunch", answer[self.folder + LUNCH_NAME].findtext(
            ".//cal:calendar-data", namespaces=NAMESPACES))
        self.assertIn("404", answer[self.folder + "no.ics"].findtext("d:status", namespaces=NAMESPACES))

    def find_in_range(self, time_range):
        body = make_xml("cal:calendar-query", (
            '<d:prop><d:getetag/></d:prop><cal:filter><cal:comp-filter name="VCALENDAR">'
            f'<cal:comp-filter name="VEVENT">{time_range}</cal:comp-filter></cal:comp-filter></cal:filter>'))
        answer = self.dav("REPORT", self.folder, body, Depth="1")
        self.assertEqual(answer.status, 207, answer.content)
        return sorted(path.removeprefix(self.folder) for path in answer.by_path())

    def test_a_query_finds_what_happens_in_a_range(self):
        self.put("club.ics", CLUB, CLUB_LATER)
        self.put("daily.ics", CLUB.replace("club@", "daily@").replace("WEEKLY;COUNT=4", "DAILY"))
        self.put("dinner.ics", DINNER)
        self.put("day.ics", "UID:day\nDTSTART;VALUE=DATE:20270106\nDTEND;VALUE=DATE:20270107")
        ranges = {
            "": ["club.ics", "daily.ics", "day.ics", "dinner.ics"],
            '<cal:time-range start="20270105T180000Z" end="20270105T190000Z"/>': ["dinner.ics"],
            '<cal:time-range start="20270105T230000Z" end="20270106T100000Z"/>': ["day.ics"],
            '<cal:time-range start="20270111T190000Z" end="20270111T200000Z"/>': ["club.ics"],
            '<cal:time-range start="20400101T000000Z"/>': ["daily.ics"],
            '<cal:time-range start="20260101T000000Z"/>': ["club.ics", "daily.ics", "day.ics", "dinner.ics"],
        }
        for time_range, names in ranges.items():
            with self.subTest(time_range=time_range):
                self.assertEqual(self.find_in_range(time_range), names)

    def test_a_filter_that_is_not_known_is_refused(self):
        body = make_xml("cal:calendar-query", (
            '<cal:filter><cal:comp-filter name="VCALENDAR"><cal:comp-filter name="VEVENT">'
            '<cal:prop-filter name="LOCATION"/></cal:comp-filter></cal:comp-filter></cal:filter>'))
        answer = self.dav("REPORT", self.folder, body)
        self.assertEqual(answer.status, 403)
        self.assertIn(b"supported-filter", answer.content)


class WriteTest(DavTestCase):
    def test_an_event_from_another_app_is_in_the_app(self):
        answer = self.put("dinner.ics", DINNER, If_None_Match="*")
        self.assertIsNone(answer.headers["ETag"])
        self.assertEqual(self.list_titles("2027-01-05", "2027-01-06"), ["Dinner"])
        content, _etag = self.read("dinner.ics")
        self.assertIn("UID:dinner@example.com", content)
        self.put("dinner.ics", DINNER, status=412, If_None_Match="*")

    def test_a_change_needs_the_newest_tag(self):
        self.put("dinner.ics", DINNER)
        _content, old_etag = self.read("dinner.ics")
        self.put("dinner.ics", DINNER.replace("Dinner", "Late dinner"), status=204, If_Match=old_etag)
        self.put("dinner.ics", DINNER, status=412, If_Match=old_etag)
        self.assertEqual(self.dav("DELETE", self.folder + "dinner.ics", If_Match=old_etag).status, 412)
        self.assertEqual(self.list_titles("2027-01-05", "2027-01-06"), ["Late dinner"])
        _content, etag = self.read("dinner.ics")
        self.assertEqual(self.dav("DELETE", self.folder + "dinner.ics", If_Match=etag).status, 204)
        self.assertEqual(self.list_titles("2027-01-05", "2027-01-06"), [])
        self.assertEqual(self.dav("GET", self.folder + "dinner.ics").status, 404)

    def test_what_was_read_can_be_sent_back_without_a_change(self):
        self.make_event(rrule="FREQ=WEEKLY", reminders=[10], colour="teal", visibility="private")
        event = self.call_ok("GET", f"/v1/events/{LUNCH_ID}")
        content, etag = self.read(LUNCH_NAME)
        answer = self.dav("PUT", self.folder + LUNCH_NAME, content.encode(), If_Match=etag)
        self.assertEqual(answer.status, 204)
        self.assertEqual(self.call_ok("GET", f"/v1/events/{LUNCH_ID}"), event)

    def test_an_app_that_drops_class_and_colour_does_not_show_a_private_event(self):
        self.make_event(colour="teal", visibility="private")
        content, _etag = self.read(LUNCH_NAME)
        lines = [line for line in content.splitlines() if not line.startswith(("CLASS", "COLOR"))]
        changed_content = "\r\n".join(lines).replace("SUMMARY:Lunch", "SUMMARY:Brunch").encode()
        self.assertEqual(self.dav("PUT", self.folder + LUNCH_NAME, changed_content).status, 204)
        event = self.call_ok("GET", f"/v1/events/{LUNCH_ID}")
        self.assertEqual((event["title"], event["visibility"], event["colour"]), ("Brunch", "private", "teal"))

    def test_a_video_call_stays_until_an_app_picks_another(self):
        link = "https://meet.example.com/lunch"
        self.make_event(video_link=link)
        content, _etag = self.read(LUNCH_NAME)
        lines = [line for line in content.splitlines() if "CONFERENCE" not in line]
        without_link = "\r\n".join(lines)
        other_link = content.replace(link, "https://meet.example.com/brunch")
        for changed_content, expected_link in (
                (content, link), (without_link, link), (other_link, "https://meet.example.com/brunch")):
            with self.subTest(expected_link=expected_link):
                answer = self.dav("PUT", self.folder + LUNCH_NAME, changed_content.encode())
                self.assertEqual(answer.status, 204)
                self.assertEqual(self.call_ok("GET", f"/v1/events/{LUNCH_ID}")["video_link"], expected_link)

    def test_a_mixed_colour_stays_until_an_app_picks_another(self):
        self.make_event(colour="#FF2968")
        content, _etag = self.read(LUNCH_NAME)
        self.assertIn("COLOR:palevioletred\r\nX-KEVIN-COLOUR:#FF2968\r\n", content)
        only_the_word = content.replace("X-KEVIN-COLOUR:#FF2968\r\n", "")
        other_word = content.replace("COLOR:palevioletred", "COLOR:teal")
        for changed_content, colour in ((content, "#FF2968"), (only_the_word, "#FF2968"), (other_word, "teal")):
            with self.subTest(colour=colour):
                answer = self.dav("PUT", self.folder + LUNCH_NAME, changed_content.encode())
                self.assertEqual(answer.status, 204)
                self.assertEqual(self.call_ok("GET", f"/v1/events/{LUNCH_ID}")["colour"], colour)

    def test_a_birthday_stays_one_when_an_app_drops_our_lines(self):
        self.make_event(
            title="Robin", kind="birthday", birth_year=1990, all_day=True, start="1990-01-05", end="1990-01-06",
            time_zone=None, rrule="FREQ=YEARLY")
        content, _etag = self.read(LUNCH_NAME)
        lines = [line for line in content.splitlines() if not line.startswith("X-KEVIN")]
        changed_content = "\r\n".join(lines).replace("SUMMARY:Robin", "SUMMARY:Robin B")
        self.assertEqual(self.dav("PUT", self.folder + LUNCH_NAME, changed_content.encode()).status, 204)
        event = self.call_ok("GET", f"/v1/events/{LUNCH_ID}")
        self.assertEqual((event["title"], event["kind"], event["birth_year"]), ("Robin B", "birthday", 1990))

    def test_files_stay_at_an_event_and_at_a_day_that_an_app_changes(self):
        uploaded = self.call_ok("POST", "/v1/files", {"file": base64.b64encode(b"ticket").decode()})
        ticket = {"id": uploaded["id"], "name": "Ticket.pdf", "size": uploaded["size"]}
        self.put("club.ics", CLUB)
        club = self.find_club()
        self.call_ok("PATCH", f"/v1/events/{club['id']}", {"base_revision": 1, "attachments": [ticket]})
        self.put("club.ics", CLUB, CLUB_LATER, status=204)
        self.assertEqual(self.find_club()["attachments"], [ticket])
        [later] = [it for it in self.list_club() if it["title"] == "Club, later"]
        self.assertEqual(self.call_ok("GET", f"/v1/events/{later['event_id']}")["attachments"], [ticket])

    def test_other_apps_see_the_mixed_colour_of_a_calendar(self):
        calendar_id = self.call_ok("POST", "/v1/calendars", {"name": "Work", "colour": "#FF2968"})["id"]
        [calendar] = self.dav("PROPFIND", f"/dav/calendars/{calendar_id}/", Depth="0").by_path().values()
        self.assertEqual(calendar.findtext(".//ic:calendar-color", namespaces=NAMESPACES), "#FF2968FF")

    def test_guests_are_in_the_event_once_and_a_change_to_them_is_seen(self):
        self.make_event(guests=[{"address": "robin@example.org", "name": "Robin"}])
        _changes, token = self.sync()
        content, etag = self.read(LUNCH_NAME)
        answer = self.dav("PUT", self.folder + LUNCH_NAME, content.encode(), If_Match=etag)
        self.assertEqual(answer.status, 204)
        content, etag = self.read(LUNCH_NAME)
        self.assertEqual((content.count("ATTENDEE"), content.count("ORGANIZER")), (1, 1))
        event = self.call_ok("GET", f"/v1/events/{LUNCH_ID}")
        self.call_ok("PATCH", f"/v1/events/{LUNCH_ID}", {
            "base_revision": event["revision"], "guests": [{"address": "kim@example.org", "name": "Kim"}]})
        new_content, new_etag = self.read(LUNCH_NAME)
        self.assertNotEqual(new_etag, etag)
        self.assertNotIn("robin@", new_content)
        self.assertEqual(self.sync(token)[0], {LUNCH_NAME: "changed"})

    def test_an_invitation_from_another_app_can_be_answered(self):
        people = (
            "ORGANIZER;CN=Robin:mailto:robin@example.org\n"
            "ATTENDEE;PARTSTAT=ACCEPTED:mailto:alex@example.com\n")
        self.put("dinner.ics", DINNER + people)
        [dinner] = self.call_ok("GET", "/v1/instances?from=2027-01-01&to=2027-02-01")["instances"]
        event = self.call_ok("GET", f"/v1/events/{dinner['event_id']}")
        self.assertEqual(event["my_answer"], "accepted")

    def test_a_series_comes_with_its_changed_occurrences(self):
        self.put("club.ics", CLUB, CLUB_LATER)
        titles = ["Club", "Club, later", "Club", "Club"]
        self.assertEqual(self.list_titles("2027-01-01", "2027-02-01"), titles)
        content, _etag = self.read("club.ics")
        self.assertEqual(content.count("BEGIN:VEVENT"), 2)
        self.put("club.ics", CLUB + "EXDATE;TZID=Europe/Paris:20270118T180000\n", status=204)
        self.assertEqual(self.list_titles("2027-01-01", "2027-02-01"), ["Club", "Club", "Club"])

    def test_a_deleted_day_stays_deleted_when_the_series_comes_back(self):
        self.put("club.ics", CLUB, CLUB_LATER)
        [later] = [it for it in self.list_club() if it["title"] == "Club, later"]
        self.call_ok("DELETE", f"/v1/events/{later['event_id']}")
        content, _etag = self.read("club.ics")
        self.assertIn("EXDATE;TZID=Europe/Paris:20270111T180000", content)
        self.assertEqual(self.dav("PUT", self.folder + "club.ics", content.encode()).status, 204)
        self.assertEqual(len(self.list_club()), 3)

    def test_changed_days_that_the_rule_skips_now_come_back_with_it(self):
        self.put("club.ics", CLUB, CLUB_LATER)
        club = self.find_club()
        other_days = club["rrule"] + ";BYDAY=TU"
        self.change_club(rrule=other_days)
        self.assertNotIn("Club, later", self.list_club_titles())
        content, _etag = self.read("club.ics")
        self.assertNotIn("Club, later", content)
        self.send_back(content.replace("SUMMARY:Club", "SUMMARY:Chess club"))
        self.change_club(rrule=club["rrule"])
        self.assertEqual(self.list_club_titles(), ["Chess club", "Club, later", "Chess club", "Chess club"])

    def test_a_changed_day_that_was_deleted_can_still_be_restored(self):
        self.put("club.ics", CLUB, CLUB_LATER)
        [later] = [it for it in self.list_club() if it["title"] == "Club, later"]
        self.call_ok("DELETE", f"/v1/events/{later['event_id']}")
        self.send_back(self.read("club.ics")[0])
        self.assertEqual(self.list_trash_titles(), ["Club, later"])
        self.call_ok("POST", f"/v1/events/{later['event_id']}/restore")
        self.assertIn("Club, later", self.list_club_titles())

    def test_a_day_that_an_app_deletes_is_in_the_trash_until_it_is_back(self):
        self.put("club.ics", CLUB, CLUB_LATER)
        deleted_days = "EXDATE;TZID=Europe/Paris:20270111T180000,20270118T180000\n"
        self.put("club.ics", CLUB + deleted_days, status=204)
        self.assertEqual(self.list_club_titles(), ["Club", "Club"])
        self.assertEqual(self.list_trash_titles(), ["Club", "Club"])
        club_path = f"/v1/events/{self.find_club()['id']}"
        self.call_ok("POST", f"{club_path}/restore?at=2027-01-11T18:00")
        self.assertEqual(self.list_club_titles(), ["Club", "Club, later", "Club"])
        self.put("club.ics", CLUB, status=204)
        self.assertEqual(self.list_trash_titles(), [])
        self.assertEqual(self.list_club_titles(), ["Club"] * 4)

    def find_club(self):
        """Returns the series."""
        row = self.service.database.row("SELECT id FROM events WHERE rrule IS NOT NULL")
        return self.call_ok("GET", f"/v1/events/{row['id']}")

    def change_club(self, **fields):
        """Changes the whole series in this app."""
        club = self.find_club()
        self.call_ok("PATCH", f"/v1/events/{club['id']}", {"base_revision": club["revision"], **fields})

    def send_back(self, content):
        self.assertEqual(self.dav("PUT", self.folder + "club.ics", content.encode()).status, 204)

    def list_club_titles(self):
        return [it["title"] for it in self.list_club()]

    def list_trash_titles(self):
        return [it["instance"]["title"] for it in self.call_ok("GET", "/v1/trash")["items"]]

    def list_club(self):
        return self.call_ok("GET", "/v1/instances?from=2027-01-01&to=2027-02-01")["instances"]

    def test_an_event_that_comes_back_after_a_delete_is_the_same_one(self):
        self.put("dinner.ics", DINNER)
        [dinner] = self.list_club()
        self.dav("DELETE", self.folder + "dinner.ics")
        self.put("again.ics", DINNER)
        [dinner_again] = self.list_club()
        self.assertEqual(dinner_again["event_id"], dinner["event_id"])
        self.assertEqual(self.dav("GET", self.folder + "dinner.ics").status, 404)
        self.read("again.ics")

    def test_a_name_can_be_used_again_for_another_event(self):
        self.put("one.ics", DINNER)
        [dinner] = self.list_club()
        self.dav("DELETE", self.folder + "one.ics")
        self.put("one.ics", DINNER.replace("dinner@", "other@").replace("Dinner", "Other"))
        self.call_ok("POST", f"/v1/events/{dinner['event_id']}/restore")
        self.assertIn("SUMMARY:Other", self.read("one.ics")[0])
        self.assertIn("SUMMARY:Dinner", self.read(f"{dinner['event_id']}.ics")[0])

    def test_reminders_are_those_of_the_other_app(self):
        alarm = "BEGIN:VALARM\nACTION:DISPLAY\nTRIGGER:-PT15M\nEND:VALARM\n"
        usual_alarm = alarm.replace("15", "30")
        for alarms, reminders in ((alarm, [15]), ("", []), (usual_alarm, None)):
            with self.subTest(reminders=reminders):
                self.dav("PUT", self.folder + "dinner.ics", make_object(DINNER + alarms))
                [instance] = self.list_club()
                self.assertEqual(instance["reminders"], reminders)

    def test_details_that_the_app_does_not_show_are_kept(self):
        self.put("dinner.ics", DINNER)
        _content, old_etag = self.read("dinner.ics")
        _changes, token = self.sync()
        self.put("dinner.ics", DINNER + "X-MOZ-LASTACK:20270101T100000Z\n", status=204)
        content, etag = self.read("dinner.ics")
        self.assertIn("X-MOZ-LASTACK:20270101T100000Z", content)
        self.assertNotEqual(etag, old_etag)
        self.assertEqual(self.sync(token)[0], {"dinner.ics": "changed"})

    def test_a_file_that_is_not_one_event_is_refused(self):
        task = make_object().replace(b"END:VCALENDAR", b"BEGIN:VTODO\r\nUID:x\r\nEND:VTODO\r\nEND:VCALENDAR")
        files = {
            b"hello": b"valid-calendar-data",
            task: b"supported-calendar-component",
            make_object(DINNER, CLUB): b"valid-calendar-object-resource",
            make_object(DINNER.replace("UID:", "X-UID:")): b"valid-calendar-object-resource",
            make_object("UID:x\nSUMMARY:No start"): b"valid-calendar-data",
        }
        for content, condition in files.items():
            with self.subTest(condition=condition):
                answer = self.dav("PUT", self.folder + "x.ics", content)
                self.assertEqual(answer.status, 403)
                self.assertIn(condition, answer.content)

    def test_the_same_event_can_not_be_there_twice(self):
        self.put("dinner.ics", DINNER)
        answer = self.put("copy.ics", DINNER, status=403)
        self.assertIn(b"no-uid-conflict", answer.content)


class SyncTest(DavTestCase):
    def test_an_app_gets_only_what_changed(self):
        self.make_event()
        self.put("dinner.ics", DINNER)
        self.put("club.ics", CLUB, CLUB_LATER)
        changes, token = self.sync()
        self.assertEqual(changes, {LUNCH_NAME: "changed", "dinner.ics": "changed", "club.ics": "changed"})
        self.assertEqual(self.sync(token), ({}, token))
        self.call_ok("PATCH", f"/v1/events/{LUNCH_ID}", {"base_revision": 1, "title": "Brunch"})
        self.dav("DELETE", self.folder + "dinner.ics")
        changes, token = self.sync(token)
        self.assertEqual(changes, {LUNCH_NAME: "changed", "dinner.ics": "gone"})
        instances = self.call_ok("GET", "/v1/instances?from=2027-01-01&to=2027-02-01")["instances"]
        [later] = [it for it in instances if it["title"] == "Club, later"]
        self.call_ok("PATCH", f"/v1/events/{later['event_id']}", {"base_revision": 1, "title": "Latest"})
        self.assertEqual(self.sync(token)[0], {"club.ics": "changed"})

    def test_an_event_that_moves_to_another_calendar_is_gone(self):
        other_id = self.call_ok("POST", "/v1/calendars", {"name": "Work", "colour": "teal"})["id"]
        self.put("dinner.ics", DINNER)
        _changes, token = self.sync()
        event_id = self.call_ok("GET", "/v1/instances?from=2027-01-01&to=2027-02-01")["instances"][0]["event_id"]
        self.call_ok("PATCH", f"/v1/events/{event_id}", {"base_revision": 1, "calendar_id": other_id})
        self.assertEqual(self.sync(token)[0], {"dinner.ics": "gone"})
        self.assertEqual(self.dav("GET", f"/dav/calendars/{other_id}/dinner.ics").status, 200)

    def test_other_reminders_of_the_calendar_start_the_sync_again(self):
        self.make_event()
        _content, old_etag = self.read(LUNCH_NAME)
        _changes, token = self.sync()
        self.call_ok("PUT", f"/v1/calendars/{self.calendar_id}/mine", {"reminders": [5]})
        body = make_xml("d:sync-collection", f"<d:sync-token>{token}</d:sync-token>")
        answer = self.dav("REPORT", self.folder, body)
        self.assertEqual(answer.status, 403)
        self.assertIn(b"valid-sync-token", answer.content)
        self.assertNotEqual(self.read(LUNCH_NAME)[1], old_etag)

    def test_a_made_up_token_is_refused(self):
        for token in ("x", "urn:kevincal:sync:999-abc", "urn:kevincal:sync:"):
            body = make_xml("d:sync-collection", f"<d:sync-token>{token}</d:sync-token>")
            self.assertEqual(self.dav("REPORT", self.folder, body).status, 403)

    def test_housekeeping_changes_no_tag(self):
        self.make_event(rrule="FREQ=WEEKLY")
        _content, etag = self.read(LUNCH_NAME)
        self.service.database.execute("UPDATE events SET written_until = '2027-01-01'")
        run_housekeeping(self.service)
        self.assertEqual(self.read(LUNCH_NAME)[1], etag)


class SharedCalendarTest(DavTestCase):
    def test_a_calendar_of_someone_else_is_not_found(self):
        self.make_event()
        self.passwords["sam"] = self.make_password("sam")
        body = make_xml("d:sync-collection", "<d:sync-token/>")
        calls = [
            ("PROPFIND", self.folder, None), ("REPORT", self.folder, body), ("PROPPATCH", self.folder, None),
            ("PROPFIND", self.folder + LUNCH_NAME, None), ("GET", self.folder + LUNCH_NAME, None),
            ("PUT", self.folder + "x.ics", make_object(DINNER)), ("DELETE", self.folder + LUNCH_NAME, None),
        ]
        for method, path, content in calls:
            with self.subTest(method=method, path=path):
                self.assertEqual(self.dav(method, path, content, token="sam", Depth="1").status, 404)

    def test_who_may_only_read_can_not_write(self):
        self.make_event()
        self.share_with_sam("read")
        self.assertIn("SUMMARY:Lunch", self.read(LUNCH_NAME, token="sam")[0])
        self.assertNotIn(b"write-content", self.dav("PROPFIND", self.folder, token="sam", Depth="0").content)
        self.put("x.ics", DINNER, status=403, token="sam")
        self.assertEqual(self.dav("DELETE", self.folder + LUNCH_NAME, token="sam").status, 403)

    def test_a_private_event_is_busy_and_keeps_its_words(self):
        self.make_event(title="Surprise", visibility="private")
        self.share_with_sam("write")
        content, _etag = self.read(LUNCH_NAME, token="sam")
        self.assertIn("SUMMARY:Busy", content)
        self.assertNotIn("Surprise", content)
        answer = self.dav("PUT", self.folder + LUNCH_NAME, content.encode(), token="sam")
        self.assertEqual(answer.status, 403)
        self.assertEqual(self.call_ok("GET", f"/v1/events/{LUNCH_ID}")["title"], "Surprise")

    def test_a_series_with_a_private_day_can_not_be_overwritten(self):
        self.put("club.ics", CLUB, CLUB_LATER.replace("Club, later", "Surprise") + "CLASS:PRIVATE\n")
        self.share_with_sam("write")
        content, _etag = self.read("club.ics", token="sam")
        self.assertNotIn("Surprise", content)
        answer = self.dav("PUT", self.folder + "club.ics", content.encode(), token="sam")
        self.assertEqual(answer.status, 403)
        self.assertIn("Surprise", self.list_titles("2027-01-01", "2027-02-01"))

    def test_someone_who_may_write_changes_the_event_for_both(self):
        self.put("dinner.ics", DINNER)
        self.share_with_sam("write")
        self.put("dinner.ics", DINNER.replace("Dinner", "Lunch"), status=204, token="sam")
        self.assertEqual(self.list_titles("2027-01-05", "2027-01-06"), ["Lunch"])


if __name__ == "__main__":
    unittest.main()
