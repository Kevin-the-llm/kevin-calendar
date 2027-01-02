"""Tests for guests, invitations and answers, through the calls."""

import io
import json
import unittest
import urllib.error

from service_for_tests import SERVICE_SECRET, ServiceForTests
from test_calendar_api import LUNCH_ID, TRIP_ID, CalendarApiTestCase

from kevincal.invitations.message import read_message
from kevincal.kevin_mail import KevinMail

MAIL_URL = "https://mail-service.example.com"
EVENT_PATH = f"/v1/events/{LUNCH_ID}"
SEND_PATH = f"{EVENT_PATH}/invitations"
ROBIN = {"address": "robin@example.org", "name": "Robin"}
SAM = {"address": "sam@example.com", "name": "Sam"}

INVITATION = """BEGIN:VCALENDAR
VERSION:2.0
METHOD:{method}
BEGIN:VEVENT
UID:{uid}
SEQUENCE:{sequence}
DTSTAMP:20270101T100000Z
DTSTART;TZID=Europe/Paris:{start}
DTEND;TZID=Europe/Paris:20270105T180000
SUMMARY:{title}
ORGANIZER;CN=Robin:mailto:robin@example.org
ATTENDEE;CN=Alex;PARTSTAT=NEEDS-ACTION;RSVP=TRUE:mailto:alex@example.com
ATTENDEE;PARTSTAT=ACCEPTED:mailto:kim@example.org
{more}END:VEVENT
END:VCALENDAR
"""

REPLY = """BEGIN:VCALENDAR
VERSION:2.0
METHOD:REPLY
BEGIN:VEVENT
UID:{uid}
DTSTAMP:20270101T100000Z
DTSTART:20261226T113000Z
ORGANIZER:mailto:alex@example.com
ATTENDEE;PARTSTAT={answer}:mailto:{guest}
{more}END:VEVENT
END:VCALENDAR
"""


def make_invitation(
        method="REQUEST", uid="party@example.org", sequence=0, start="20270105T160000", title="Party", more=""):
    """Returns the message that Robin sends to Alex."""
    return INVITATION.format(
        method=method, uid=uid, sequence=sequence, start=start, title=title, more=more)


def make_reply(answer, guest="robin@example.org", uid=LUNCH_ID, more=""):
    """Returns the message of a guest to Alex."""
    return REPLY.format(answer=answer, guest=guest, uid=uid, more=more)


def unfold(ics):
    """Returns an .ics text with its long lines in one piece."""
    return ics.replace("\r\n ", "")


class FakeKevinMail:
    """Answers in place of urllib, and keeps the messages that were sent."""

    def __init__(self):
        self.accounts = [{"id": "a_1", "email": "alex@example.com"}]
        self.sent = []
        self.keys = []
        self.failing_status = None
        self.is_down = False

    def __call__(self, request, timeout):
        if self.is_down:
            raise urllib.error.URLError("no route")
        path = request.full_url.removeprefix(MAIL_URL)
        if request.get_method() == "GET":
            answers = {
                "/v1/accounts": {"accounts": self.accounts},
                "/v1/contacts": {"contacts": [{"email": "Robin@example.org", "name": "Robin"}]},
            }
            return io.BytesIO(json.dumps(answers[path]).encode())
        if self.failing_status is not None:
            body = io.BytesIO(b'{"error": "The mail server refused it."}')
            raise urllib.error.HTTPError(request.full_url, self.failing_status, "no", {}, body)
        self.sent.append(json.loads(request.data))
        self.keys.append(request.get_header("Idempotency-key"))
        return io.BytesIO(b'{"message_id": "m_1", "thread_id": "t_1"}')


class GuestsTestCase(CalendarApiTestCase):
    """A service with a Kevin Email. Sam has signed in too."""

    def setUp(self):
        self.mail = FakeKevinMail()
        self.service = ServiceForTests(self, KevinMail(MAIL_URL, self.mail))
        self.calendar_id = self.list_calendars()[0]["id"]
        self.list_calendars(token="sam")

    def get_lunch(self):
        return self.call_ok("GET", EVENT_PATH, schema="Event")

    def send(self):
        return self.call_ok("POST", SEND_PATH, schema="GuestsToTell")

    def list_sent(self):
        """Returns (method, addresses) of each message that went out by email."""
        sent = []
        for mail in self.mail.sent:
            sent.append((mail["calendar"]["method"], [person["email"] for person in mail["to"]]))
        return sent

    def list_instances(self, token="alex"):
        path = "/v1/instances?from=2026-12-01&to=2027-03-01"
        return self.call_ok("GET", path, schema="InstanceList", token=token)["instances"]

    def call_service(self, path, ics, status=200, schema=None, **fields):
        """Makes a call as Kevin Email does for Alex."""
        body = {
            "ics": ics, "sender": "robin@example.org", "my_address": "alex@example.com",
            "is_verified": True, "is_known_sender": True, **fields}
        headers = {"X-MCP-Secret": SERVICE_SECRET, "X-User-Email": "alex@example.com"}
        actual_status, answer = self.service.call("POST", path, body, token=None, headers=headers)
        self.assertEqual(actual_status, status, answer)
        if schema:
            self.assert_matches_schema(answer, schema)
        return answer

    def receive(self, ics, **fields):
        """Returns what a message from the mail did."""
        return self.call_service(
            "/v1/service/invitations", ics, schema="MailMessageResult", **fields)["did"]


class GuestListTest(GuestsTestCase):
    def test_an_event_keeps_its_guests(self):
        event = self.make_event(guests=[ROBIN, {**SAM, "is_optional": True}])
        self.assertEqual([guest["address"] for guest in event["guests"]], ["robin@example.org", "sam@example.com"])
        self.assertEqual([guest["is_optional"] for guest in event["guests"]], [False, True])
        self.assertEqual(event["organizer"], {"address": "alex@example.com", "name": "Alex", "is_me": True})
        self.assertEqual((event["guests_to_tell"], event["my_answer"]), (2, None))

    def test_saving_sends_nothing(self):
        self.make_event(guests=[ROBIN, SAM])
        self.assertEqual(self.mail.sent, [])
        self.assertEqual(self.list_instances(token="sam"), [])

    def test_wrong_guests_are_refused(self):
        self.make_event()
        for guests in ["robin@example.org", [{}], [{"address": "robin"}], [{"address": "a@b.c\r\nBcc: d@e.f"}]]:
            with self.subTest(guests=guests):
                self.assert_refused(400, "PATCH", EVENT_PATH, {"base_revision": 1, "guests": guests})

    def test_the_guests_are_hidden_with_the_other_details(self):
        self.make_event(guests=[ROBIN], visibility="private")
        self.call_ok(
            "PUT", f"/v1/calendars/{self.calendar_id}/shares",
            {"user_id": "u_sam@example.com", "role": "read"}, schema="Shares")
        event = self.call_ok("GET", EVENT_PATH, schema="Event", token="sam")
        self.assertEqual((event["guests"], event["organizer"]), ([], None))

    def test_contacts_come_from_kevin_email(self):
        answer = self.call_ok("GET", "/v1/contacts", schema="Contacts")
        self.assertEqual(answer, {"can_email": True, "contacts": [ROBIN]})
        self.mail.is_down = True
        self.assertEqual(self.call_ok("GET", "/v1/contacts")["contacts"], [])

    def test_an_export_holds_the_guests(self):
        self.make_event(guests=[ROBIN])
        calendar = self.service.services.calendars.get("u_alex@example.com", self.calendar_id)
        _calendar, content = self.service.services.exporter.write("u_alex@example.com", calendar.id)
        unfolded = unfold(content.decode())
        self.assertIn("mailto:robin@example.org", unfolded)
        self.assertIn('ORGANIZER;CN="Alex":mailto:alex@example.com', unfolded)


class SendingTest(GuestsTestCase):
    def test_guests_elsewhere_get_an_email(self):
        self.make_event(guests=[ROBIN], location="Cafe")
        self.assertEqual(self.send(), {"guests_to_tell": 0})
        [mail] = self.mail.sent
        self.assertEqual((mail["account_id"], mail["subject"]), ("a_1", "Invitation: Lunch"))
        self.assertIn("Sat 26 Dec 2026, 12:30 to 14:30 (Europe/Paris)", mail["body_text"])
        message = read_message(mail["calendar"]["ics"])
        self.assertEqual((message.method, message.uid, message.sequence), ("REQUEST", LUNCH_ID, 0))
        self.assertNotIn("Personal", mail["calendar"]["ics"])

    def test_the_email_has_the_link_of_the_video_call(self):
        link = "https://meet.example.com/lunch"
        self.make_event(guests=[ROBIN], video_link=link)
        self.send()
        [mail] = self.mail.sent
        self.assertIn(f"Video call: {link}", mail["body_text"])
        self.assertIn(f"CONFERENCE;VALUE=URI;FEATURE=VIDEO:{link}", unfold(mail["calendar"]["ics"]))

    def test_sending_again_sends_nothing(self):
        self.make_event(guests=[ROBIN])
        self.send()
        self.send()
        self.assertEqual(len(self.mail.sent), 1)

    def test_a_change_makes_an_update(self):
        self.make_event(guests=[ROBIN])
        self.send()
        changed = self.call_ok("PATCH", EVENT_PATH, {"base_revision": 1, "location": "Park"}, schema="Event")
        self.assertEqual(changed["guests_to_tell"], 1)
        self.send()
        self.assertEqual(self.mail.sent[1]["subject"], "Updated invitation: Lunch")
        self.assertEqual(read_message(self.mail.sent[1]["calendar"]["ics"]).sequence, 1)

    def test_what_only_the_person_sees_makes_no_update(self):
        self.make_event(guests=[ROBIN])
        self.send()
        changed = self.call_ok(
            "PATCH", EVENT_PATH, {"base_revision": 1, "colour": "teal", "reminders": [5]}, schema="Event")
        self.assertEqual(changed["guests_to_tell"], 0)

    def test_only_a_new_guest_hears_about_it(self):
        self.make_event(guests=[ROBIN])
        self.send()
        kim = {"address": "kim@example.org"}
        self.call_ok("PATCH", EVENT_PATH, {"base_revision": 1, "guests": [ROBIN, kim]})
        self.send()
        self.assertEqual(self.list_sent()[1], ("REQUEST", ["kim@example.org"]))

    def test_someone_who_is_taken_off_gets_a_cancellation(self):
        self.make_event(guests=[ROBIN])
        self.send()
        changed = self.call_ok("PATCH", EVENT_PATH, {"base_revision": 1, "guests": []}, schema="Event")
        self.assertEqual((changed["guests"], changed["guests_to_tell"]), ([], 1))
        self.send()
        self.assertEqual(self.list_sent()[1], ("CANCEL", ["robin@example.org"]))
        # Invited again, with a message that is not a repeated one.
        self.call_ok("PATCH", EVENT_PATH, {"base_revision": 1, "guests": [ROBIN]})
        self.send()
        self.assertEqual(self.list_sent()[2], ("REQUEST", ["robin@example.org"]))
        self.assertEqual(len(set(self.mail.keys)), 3)

    def test_someone_who_was_never_told_is_just_gone(self):
        self.make_event(guests=[ROBIN])
        changed = self.call_ok("PATCH", EVENT_PATH, {"base_revision": 1, "guests": []}, schema="Event")
        self.assertEqual(changed["guests_to_tell"], 0)

    def test_a_deleted_event_is_cancelled(self):
        self.make_event(guests=[ROBIN])
        self.send()
        self.call_ok("DELETE", EVENT_PATH)
        self.assertEqual(self.send(), {"guests_to_tell": 0})
        self.assertEqual(self.list_sent()[1], ("CANCEL", ["robin@example.org"]))
        self.assertIn("STATUS:CANCELLED", self.mail.sent[1]["calendar"]["ics"])
        restored = self.call_ok("POST", f"{EVENT_PATH}/restore", schema="Event")
        self.assertEqual(restored["guests_to_tell"], 1)

    def test_an_event_from_the_trash_goes_out_again(self):
        self.make_event(guests=[ROBIN])
        self.send()
        self.call_ok("DELETE", EVENT_PATH)
        self.send()
        [item] = self.call_ok("GET", "/v1/trash", schema="Trash")["items"]
        self.assertIsNone(item["instance"]["my_answer"])
        restored = self.call_ok("POST", f"{EVENT_PATH}/restore")
        self.assertEqual(restored["guests_to_tell"], 1)

    def test_a_refused_message_can_be_sent_again(self):
        self.make_event(guests=[ROBIN])
        self.mail.failing_status = 502
        answer = self.assert_refused(502, "POST", SEND_PATH)
        self.assertEqual((answer["code"], answer["error"]), ("not_sent", "The mail server refused it."))
        self.assertEqual(self.get_lunch()["guests_to_tell"], 1)
        self.mail.failing_status = None
        self.send()
        self.assertEqual(read_message(self.mail.sent[0]["calendar"]["ics"]).sequence, 0)

    def test_an_unclear_send_says_so(self):
        self.make_event(guests=[ROBIN])
        self.mail.failing_status = 409
        self.assertEqual(self.assert_refused(409, "POST", SEND_PATH)["code"], "maybe_sent")

    def test_a_person_without_a_mailbox_hears_what_to_do(self):
        self.make_event(guests=[ROBIN])
        self.mail.accounts = []
        self.assertIn("Kevin Email", self.assert_refused(502, "POST", SEND_PATH)["error"])

    def test_a_series_goes_out_with_its_changed_occurrences(self):
        self.make_event(guests=[ROBIN], rrule="FREQ=WEEKLY;COUNT=3")
        self.send()
        path = EVENT_PATH + "?scope=this&at=2027-01-02T12:30"
        occurrence = self.call_ok("PATCH", path, {"base_revision": 1, "title": "Brunch"}, schema="Event")
        self.assertEqual((len(occurrence["guests"]), occurrence["guests_to_tell"]), (1, 1))
        self.send()
        ics = self.mail.sent[1]["calendar"]["ics"]
        self.assertIn("RRULE:FREQ=WEEKLY;COUNT=3", ics)
        self.assertIn("RECURRENCE-ID;TZID=Europe/Paris:20270102T123000", ics)

    def test_only_the_organizer_sends(self):
        self.make_event(guests=[ROBIN])
        self.call_ok(
            "PUT", f"/v1/calendars/{self.calendar_id}/shares", {"user_id": "u_sam@example.com", "role": "write"})
        self.assert_refused(403, "POST", SEND_PATH, token="sam")
        self.assert_refused(403, "PATCH", EVENT_PATH, {"base_revision": 1, "guests": []}, token="sam")


class RepliesTest(GuestsTestCase):
    def setUp(self):
        super().setUp()
        self.make_event(guests=[ROBIN])
        self.send()

    def get_guest(self):
        [guest] = self.get_lunch()["guests"]
        return guest

    def test_an_answer_arrives(self):
        did = self.receive(make_reply("ACCEPTED", more="COMMENT:I bring cake\n"), is_verified=False)
        self.assertEqual(did, "answered")
        self.assertEqual((self.get_guest()["answer"], self.get_guest()["note"]), ("accepted", "I bring cake"))
        self.assertEqual(self.get_lunch()["guests_to_tell"], 0)

    def test_nobody_answers_for_someone_else(self):
        self.assertEqual(self.receive(make_reply("DECLINED"), sender="eve@example.net"), "ignored")
        self.assertEqual(
            self.receive(make_reply("ACCEPTED", guest="eve@example.net"), sender="eve@example.net"), "ignored")
        self.assertEqual(self.get_guest()["answer"], "needs_action")

    def test_google_may_answer_for_its_users(self):
        google = "calendar-notification@google.com"
        self.assertEqual(self.receive(make_reply("DECLINED"), sender=google, is_verified=False), "ignored")
        self.assertEqual(self.receive(make_reply("DECLINED"), sender=google), "answered")

    def test_another_time_goes_into_the_note(self):
        counter = make_reply("TENTATIVE").replace("METHOD:REPLY", "METHOD:COUNTER")
        counter = counter.replace("20261226T113000Z", "20261227T113000Z")
        self.assertEqual(self.receive(counter), "answered")
        self.assertEqual(self.get_guest()["note"], "Asks for 27 Dec 2026, 12:30.")
        self.assertEqual(self.get_guest()["answer"], "needs_action")

    def test_an_answer_stays_when_the_event_changes(self):
        self.receive(make_reply("ACCEPTED"))
        self.call_ok("PATCH", EVENT_PATH, {"base_revision": 1, "title": "Dinner", "guests": [ROBIN]})
        self.assertEqual(self.get_guest()["answer"], "accepted")


class InvitedTest(GuestsTestCase):
    def get_party(self):
        [instance] = self.list_instances()
        return self.call_ok("GET", f"/v1/events/{instance['event_id']}", schema="Event")

    def test_an_invitation_from_someone_known_waits_in_the_calendar(self):
        self.assertEqual(self.receive(make_invitation()), "added")
        self.assertEqual(self.list_instances()[0]["my_answer"], "needs_action")
        party = self.get_party()
        self.assertEqual(party["organizer"], {"address": "robin@example.org", "name": "Robin", "is_me": False})
        self.assertEqual(
            [(guest["address"], guest["answer"]) for guest in party["guests"]],
            [("alex@example.com", "needs_action"), ("kim@example.org", "accepted")])

    def test_google_speaks_only_for_the_organizer_it_names(self):
        google = "calendar-notification@google.com"
        self.receive(make_invitation())
        for method in ["REQUEST", "CANCEL"]:
            forged = make_invitation(method, sequence=1, title="Forged")
            forged = forged.replace("mailto:robin@example.org", "mailto:eve@example.net")
            self.assertEqual(self.receive(forged, sender=google), "ignored")
        self.assertEqual(self.get_party()["title"], "Party")
        self.assertEqual(self.get_party()["status"], "confirmed")
        update = make_invitation(sequence=1, title="Big party")
        self.assertEqual(self.receive(update, sender=google), "updated")

    def test_strangers_add_nothing(self):
        self.assertEqual(self.receive(make_invitation(), is_known_sender=False), "ignored")
        self.assertEqual(self.receive(make_invitation(), is_verified=False), "ignored")
        self.assertEqual(self.list_instances(), [])

    def test_the_organizer_changes_and_cancels_it(self):
        self.receive(make_invitation())
        self.assertEqual(self.receive(make_invitation(sequence=1, title="Big party")), "updated")
        self.assertEqual(self.get_party()["title"], "Big party")
        self.assertEqual(self.receive(make_invitation(sequence=0)), "ignored")
        self.assertEqual(self.receive(make_invitation("CANCEL", sequence=2)), "cancelled")
        self.assertEqual((self.get_party()["status"], self.get_party()["busy"]), ("cancelled", False))

    def test_nobody_else_changes_it(self):
        self.receive(make_invitation())
        self.assertEqual(self.receive(make_invitation("CANCEL", sequence=1), sender="eve@example.net"), "ignored")
        self.assertEqual(self.receive(make_invitation("CANCEL", sequence=1), is_verified=False), "ignored")
        forged = make_invitation(sequence=1, title="Evil").replace("robin@example.org", "eve@example.net")
        self.assertEqual(self.receive(forged, sender="eve@example.net"), "ignored")
        self.assertEqual(self.get_party()["title"], "Party")

    def test_an_invitation_never_touches_a_persons_own_event(self):
        self.make_event()
        self.assertEqual(self.receive(make_invitation(uid=LUNCH_ID)), "ignored")
        self.assertEqual(self.get_lunch()["title"], "Lunch")

    def test_one_occurrence_changes(self):
        self.receive(make_invitation(more="RRULE:FREQ=WEEKLY;COUNT=2\n"))
        moved = make_invitation(
            sequence=1, title="Late party", start="20270112T170000",
            more="RECURRENCE-ID;TZID=Europe/Paris:20270112T160000\n").replace("20270105T180000", "20270112T180000")
        self.assertEqual(self.receive(moved), "updated")
        instances = self.list_instances()
        self.assertEqual([instance["title"] for instance in instances], ["Party", "Late party"])
        self.assertEqual([instance["my_answer"] for instance in instances], ["needs_action", "needs_action"])
        cancelled = moved.replace("METHOD:REQUEST", "METHOD:CANCEL")
        self.assertEqual(self.receive(cancelled), "cancelled")
        self.assertEqual([instance["status"] for instance in self.list_instances()], ["confirmed", "cancelled"])

    def test_an_answer_goes_to_the_organizer(self):
        self.receive(make_invitation())
        path = f"/v1/events/{self.get_party()['id']}/answer"
        answer = self.call_ok("POST", path, {"answer": "accepted", "note": "Yes, please"}, schema="AnswerKept")
        self.assertTrue(answer["is_sent"])
        [mail] = self.mail.sent
        self.assertEqual(mail["to"], [{"email": "robin@example.org", "name": "Robin"}])
        self.assertEqual(mail["subject"], "Accepted: Party")
        message = read_message(mail["calendar"]["ics"])
        self.assertEqual((message.method, message.uid), ("REPLY", "party@example.org"))
        self.assertIn("PARTSTAT=ACCEPTED", unfold(mail["calendar"]["ics"]))
        self.assertNotIn("kim@example.org", mail["calendar"]["ics"])
        party = self.get_party()
        self.assertEqual((party["my_answer"], party["guests"][0]["answer"]), ("accepted", "accepted"))
        # An update doesn't ask again.
        self.receive(make_invitation(sequence=1, title="Big party"))
        self.assertEqual(self.get_party()["my_answer"], "accepted")

    def test_an_answer_stays_when_it_can_not_be_sent(self):
        self.receive(make_invitation())
        self.mail.is_down = True
        path = f"/v1/events/{self.get_party()['id']}/answer"
        self.assertFalse(self.call_ok("POST", path, {"answer": "declined"})["is_sent"])
        self.assertEqual((self.get_party()["my_answer"], self.get_party()["is_reply_due"]), ("declined", True))

    def test_its_words_are_not_the_persons_own(self):
        self.receive(make_invitation())
        authors = self.service.services.events.authors
        self.assertFalse(authors.is_only_author("u_alex@example.com", self.get_party()["id"]))

    def test_only_an_invitation_can_be_answered(self):
        self.make_event(guests=[ROBIN])
        self.assert_refused(404, "POST", f"{EVENT_PATH}/answer", {"answer": "accepted"})
        self.assert_refused(404, "POST", f"/v1/events/{TRIP_ID}/answer", {"answer": "accepted"})

    def test_a_guest_can_not_change_the_guests(self):
        self.receive(make_invitation())
        path = f"/v1/events/{self.get_party()['id']}"
        self.assert_refused(403, "PATCH", path, {"base_revision": 1, "guests": []})


class MailCardTest(GuestsTestCase):
    def look(self, ics, **fields):
        return self.call_service("/v1/service/invitations/look", ics, schema="InvitationInMail", **fields)

    def test_looking_changes_nothing(self):
        card = self.look(make_invitation(), is_known_sender=False)
        self.assertEqual((card["title"], card["start"], card["event_id"]), ("Party", "2027-01-05T16:00", None))
        self.assertEqual(self.list_instances(), [])

    def test_answering_adds_it_and_returns_the_mail(self):
        mail = self.call_service(
            "/v1/service/invitations/answer", make_invitation(), schema="AnswerMail",
            is_known_sender=False, is_verified=False, answer="tentative")
        self.assertEqual((mail["subject"], mail["calendar"]["method"]), ("Maybe: Party", "REPLY"))
        card = self.look(make_invitation())
        self.assertEqual(card["my_answer"], "tentative")
        self.assertIsNotNone(card["event_id"])

    def test_what_is_no_invitation_is_refused(self):
        for ics in ["hello", make_invitation("PUBLISH"), make_invitation(uid="")]:
            with self.subTest(ics=ics[:60]):
                self.call_service("/v1/service/invitations/look", ics, status=422)

    def test_only_kevins_services_get_in(self):
        body = {"ics": make_invitation(), "sender": "robin@example.org"}
        for headers in [{}, {"X-MCP-Secret": "wrong", "X-User-Email": "alex@example.com"}]:
            status, _answer = self.service.call(
                "POST", "/v1/service/invitations", body, token="alex", headers=headers)
            self.assertEqual(status, 401)

    def test_someone_without_a_calendar_is_not_found(self):
        headers = {"X-MCP-Secret": SERVICE_SECRET, "X-User-Email": "kim@example.org"}
        status, _answer = self.service.call(
            "POST", "/v1/service/invitations", {}, token=None, headers=headers)
        self.assertEqual(status, 404)


class HouseholdTest(GuestsTestCase):
    def setUp(self):
        super().setUp()
        self.make_event(guests=[SAM])
        self.send()

    def get_copy(self):
        [instance] = self.list_instances(token="sam")
        return self.call_ok("GET", f"/v1/events/{instance['event_id']}", schema="Event", token="sam")

    def test_someone_at_home_gets_no_email(self):
        self.assertEqual(self.mail.sent, [])
        copy = self.get_copy()
        self.assertEqual((copy["title"], copy["my_answer"]), ("Lunch", "needs_action"))
        self.assertEqual(copy["organizer"]["address"], "alex@example.com")

    def test_their_answer_shows_at_once(self):
        path = f"/v1/events/{self.get_copy()['id']}/answer"
        answer = self.call_ok("POST", path, {"answer": "accepted"}, token="sam")
        self.assertTrue(answer["is_sent"])
        self.assertEqual(self.get_lunch()["guests"][0]["answer"], "accepted")
        self.assertEqual(self.mail.sent, [])

    def test_changes_and_the_end_reach_them(self):
        self.call_ok("PATCH", EVENT_PATH, {"base_revision": 1, "title": "Dinner"})
        self.send()
        self.assertEqual(self.get_copy()["title"], "Dinner")
        self.call_ok("DELETE", EVENT_PATH)
        self.send()
        self.assertEqual(self.get_copy()["status"], "cancelled")

    def test_the_event_itself_makes_no_guest_busy(self):
        path = f"/v1/events/{self.get_copy()['id']}/answer"
        self.call_ok("POST", path, {"answer": "accepted"}, token="sam")
        body = {"addresses": ["sam@example.com"], "from": "2026-12-26", "to": "2026-12-28"}
        [sam] = self.call_ok("POST", "/v1/busy-times", body)["people"]
        self.assertEqual(len(sam["busy"]), 1)
        [sam] = self.call_ok("POST", "/v1/busy-times", {**body, "without_event_id": LUNCH_ID})["people"]
        self.assertEqual(sam["busy"], [])

    def test_it_works_without_kevin_email(self):
        self.service.services.invitations.guest_list.kevin_mail = None
        self.call_ok("PATCH", EVENT_PATH, {"base_revision": 1, "title": "Dinner"})
        self.send()
        self.assertEqual(self.get_copy()["title"], "Dinner")


class BusyTimesTest(GuestsTestCase):
    def list_busy(self, **fields):
        body = {"addresses": ["alex@example.com", "kim@example.org"], "from": "2026-12-26", "to": "2026-12-28"}
        answer = self.call_ok("POST", "/v1/busy-times", {**body, **fields}, schema="BusyTimes", token="sam")
        alex, kim = answer["people"]
        self.assertEqual(kim, {"address": "kim@example.org", "is_known": False, "busy": []})
        return [(span["start"][5:16], span["end"][5:16]) for span in alex["busy"]]

    def test_overlapping_events_are_one_time(self):
        self.make_event()
        self.make_event(TRIP_ID, start="2026-12-26T14:00", end="2026-12-26T16:00")
        self.assertEqual(self.list_busy(), [("12-26T11:30", "12-26T15:00")])
        self.assertEqual(self.list_busy(without_event_id=TRIP_ID), [("12-26T11:30", "12-26T13:30")])

    def test_a_whole_day_goes_from_midnight_to_midnight(self):
        self.make_event(all_day=True, start="2026-12-26", end="2026-12-27")
        self.assertEqual(self.list_busy(), [("12-25T23:00", "12-26T23:00")])

    def test_what_is_free_or_not_answered_does_not_count(self):
        self.make_event(busy=False)
        party = make_invitation(start="20261226T160000").replace("20270105T180000", "20261226T180000")
        self.receive(party)
        self.assertEqual(self.list_busy(), [])

    def test_too_long_a_time_is_refused(self):
        body = {"addresses": [], "from": "2026-01-01", "to": "2026-12-28"}
        self.assert_refused(400, "POST", "/v1/busy-times", body)


if __name__ == "__main__":
    unittest.main()
