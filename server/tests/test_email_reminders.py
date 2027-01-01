"""Tests for the reminders that come by email."""

import datetime
import smtplib
import unittest
from unittest import mock

from service_for_tests import SAM
from test_calendar_api import LUNCH_ID, TRIP_ID, CalendarApiTestCase

from kevincal.mail import MailDown
from kevincal.mail.mailbox import Mailbox

LUNCH_PATH = f"/v1/events/{LUNCH_ID}"


def utc(day, hour, minute=0):
    """Returns a moment in January 2027. Paris is an hour ahead then."""
    return datetime.datetime(2027, 1, day, hour, minute, tzinfo=datetime.UTC)


class FakeMailbox:
    """Keeps the mails that it should send."""

    def __init__(self):
        self.mails = []
        self.tries = 0
        self.is_down = False

    def send(self, address, subject, text):
        self.tries += 1
        if self.is_down:
            raise MailDown("SMTPServerDisconnected")
        self.mails.append((address, subject, text))


class EmailRemindersTestCase(CalendarApiTestCase):
    def setUp(self):
        super().setUp()
        self.mailbox = FakeMailbox()
        self.mailer = self.service.services.reminder_mailer
        self.mailer.mailbox = self.mailbox
        self.mailer.clock = lambda: self.now

    def change_calendar(self, token="alex", **fields):
        path = f"/v1/calendars/{self.calendar_id}/mine"
        return self.call_ok("PUT", path, fields, schema="Calendar", token=token)

    def send_at(self, moment):
        """Lets the time be a moment. Returns the subjects of the mails that go out."""
        self.now = moment
        self.mailbox.mails = []
        self.mailer.send_all()
        return [subject for _address, subject, _text in self.mailbox.mails]

    def make_lunch(self, **fields):
        """Makes a lunch on Monday 4 January at 12:00 in Paris."""
        times = {"start": "2027-01-04T12:00", "end": "2027-01-04T13:30"}
        return self.make_event(**{**times, **fields})


class SendTest(EmailRemindersTestCase):
    def test_sends_one_mail_when_its_time_has_come(self):
        self.make_lunch(email_reminders=[60], location="Chez Paul")
        self.assertEqual(self.send_at(utc(4, 9, 59)), [])
        self.assertEqual(
            self.send_at(utc(4, 10)), ["Reminder: Lunch, Monday 4 January 2027, 12:00 pm to 1:30 pm"])
        [(address, _subject, text)] = self.mailbox.mails
        self.assertEqual(address, "alex@example.com")
        self.assertIn("Where: Chez Paul\nCalendar: Personal\n", text)
        self.assertEqual(self.send_at(utc(4, 10, 1)), [])

    def test_a_restart_sends_nothing_again(self):
        self.make_lunch(email_reminders=[60])
        self.send_at(utc(4, 10))
        self.mailer._last_looks.clear()
        self.assertEqual(self.send_at(utc(4, 10, 1)), [])

    def test_a_late_mail_still_helps_for_an_hour(self):
        self.make_lunch(email_reminders=[60])
        self.assertEqual(len(self.send_at(utc(4, 10, 59))), 1)

    def test_a_later_one_does_not(self):
        self.make_lunch(email_reminders=[60])
        self.assertEqual(self.send_at(utc(4, 11)), [])

    def test_an_event_has_those_of_its_calendar_until_it_gets_its_own(self):
        self.change_calendar(email_reminders=[30], email_reminders_all_day=[420])
        self.make_lunch()
        self.make_event(
            TRIP_ID, title="Trip", all_day=True, start="2027-01-05", end="2027-01-07", time_zone=None)
        self.assertEqual(len(self.send_at(utc(4, 10, 30))), 1)
        # Seven hours before midnight in Paris.
        self.assertEqual(
            self.send_at(utc(4, 16)),
            ["Reminder: Trip, Tuesday 5 January 2027 to Wednesday 6 January 2027"])

        self.call_ok("PATCH", LUNCH_PATH, {"base_revision": 1, "start": "2027-01-11T12:00",
                                           "end": "2027-01-11T13:00", "email_reminders": []})
        self.assertEqual(self.send_at(utc(11, 10, 30)), [])

    def test_a_moved_event_reminds_again(self):
        self.make_lunch(email_reminders=[60])
        self.assertEqual(len(self.send_at(utc(4, 10))), 1)
        self.call_ok("PATCH", LUNCH_PATH, {
            "base_revision": 1, "start": "2027-01-04T15:00", "end": "2027-01-04T16:00"})
        self.assertEqual(len(self.send_at(utc(4, 13))), 1)

    def test_each_time_of_a_series_reminds(self):
        self.make_lunch(email_reminders=[60], rrule="FREQ=WEEKLY;COUNT=3")
        self.assertEqual(len(self.send_at(utc(4, 10))), 1)
        self.assertEqual(len(self.send_at(utc(11, 10))), 1)
        self.call_ok("DELETE", LUNCH_PATH + "?scope=this&at=2027-01-18T12:00")
        self.assertEqual(self.send_at(utc(18, 10)), [])

    def test_a_reminder_weeks_before(self):
        self.make_lunch(start="2027-01-29T12:00", end="2027-01-29T13:00", email_reminders=[40320])
        self.assertEqual(len(self.send_at(utc(1, 11))), 1)

    def test_a_title_cannot_add_lines_to_the_mail(self):
        self.make_lunch(title="Lunch\r\nBcc: all@example.com", email_reminders=[60])
        [subject] = self.send_at(utc(4, 10))
        self.assertIn("Lunch Bcc: all@example.com,", subject)

    def test_the_time_is_written_as_in_the_settings(self):
        self.call_ok("PUT", "/v1/settings", {"time_format": "24h", "time_zone": "Asia/Tokyo"})
        self.make_lunch(email_reminders=[60])
        self.assertEqual(
            self.send_at(utc(4, 10)), ["Reminder: Lunch, Monday 4 January 2027, 20:00 to 21:30"])


class WhoGetsThemTest(EmailRemindersTestCase):
    def setUp(self):
        super().setUp()
        self.call_ok("GET", "/v1/me", token="sam")
        self.call_ok("PUT", f"/v1/calendars/{self.calendar_id}/shares", {"user_id": SAM.id, "role": "freebusy"})
        self.make_lunch(title="Surprise party")

    def test_someone_who_may_only_see_when_gets_no_title(self):
        self.change_calendar(token="sam", email_reminders=[60])
        [subject] = self.send_at(utc(4, 10))
        self.assertTrue(subject.startswith("Reminder: Busy, "))
        self.assertEqual(self.mailbox.mails[0][0], "sam@example.com")

    def test_someone_no_longer_an_owner_gets_nothing(self):
        self.change_calendar(token="sam", email_reminders=[60])
        del self.service.auth.people_by_token["sam"]
        self.assertEqual(self.send_at(utc(4, 10)), [])


class ProblemTest(EmailRemindersTestCase):
    def test_rests_after_a_problem_and_then_tries_again(self):
        self.make_lunch(email_reminders=[60])
        self.mailbox.is_down = True
        self.send_at(utc(4, 10))
        self.send_at(utc(4, 10, 4))
        self.assertEqual(self.mailbox.tries, 1)
        self.mailbox.is_down = False
        self.assertEqual(len(self.send_at(utc(4, 10, 5))), 1)

    def test_the_app_hears_whether_this_home_sends_emails(self):
        self.assertTrue(self.call_ok("GET", "/v1/me", schema="Me")["sends_email"])


class MailboxTest(unittest.TestCase):
    def make_mailbox(self, port):
        return Mailbox("mail.example.com", port, "kevin", "s3cret", "kevin@example.com", tls_context=None)

    def test_the_login_waits_for_encryption(self):
        with mock.patch("smtplib.SMTP") as connect:
            self.make_mailbox(587).send("alex@example.com", "Reminder: Café", "Hello\n")
        server = connect.return_value
        calls = [call[0] for call in server.method_calls]
        self.assertEqual(calls[0], "starttls")
        logged_in = server.__enter__.return_value
        logged_in.login.assert_called_once_with("kevin", "s3cret")
        message = logged_in.send_message.call_args.args[0]
        self.assertEqual((message["To"], message["Subject"]), ("alex@example.com", "Reminder: Café"))

    def test_sends_nothing_without_encryption(self):
        with mock.patch("smtplib.SMTP") as connect:
            server = connect.return_value
            server.starttls.side_effect = smtplib.SMTPNotSupportedError()
            with self.assertRaises(MailDown):
                self.make_mailbox(587).send("alex@example.com", "Reminder", "Hello\n")
        server.close.assert_called_once()
        server.__enter__.return_value.login.assert_not_called()

    def test_a_problem_says_nothing_about_the_person(self):
        with mock.patch("smtplib.SMTP_SSL") as connect:
            connect.side_effect = smtplib.SMTPRecipientsRefused({"alex@example.com": (550, b"No")})
            with self.assertRaises(MailDown) as caught:
                self.make_mailbox(465).send("alex@example.com", "Reminder", "Hello\n")
        self.assertEqual(str(caught.exception), "SMTPRecipientsRefused")


if __name__ == "__main__":
    unittest.main()
