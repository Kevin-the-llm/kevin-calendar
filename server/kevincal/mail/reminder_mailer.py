"""Sends each reminder by email when its time has come."""

import datetime
import threading

from ..logjson import hide_id, log
from . import MailDown
from .words import write_mail

SECONDS_BETWEEN_LOOKS = 30

# A reminder that couldn't be sent for this long is too late to help.
LATEST = datetime.timedelta(hours=1)

# Without a change the next reminders are worked out again after this.
TIME_BETWEEN_FULL_LOOKS = datetime.timedelta(hours=1)

# Trying a wrong password over and over can lock the account.
REST_AFTER_PROBLEM = datetime.timedelta(minutes=5)


def _utc_now():
    """Returns the moment it is now."""
    return datetime.datetime.now(datetime.UTC)


class ReminderMailer:
    """Sends to the address that each person signs in with, and to no other.

    mailbox is None on a home server without one. Then this does nothing."""

    def __init__(self, mailbox, auth, people, changes, finder, sent, clock=_utc_now):
        self.mailbox = mailbox
        self.auth = auth
        self.people = people
        self.changes = changes
        self.finder = finder
        self.sent = sent
        self.clock = clock
        # Person to (their newest change, when it was, the next reminders).
        self._last_looks = {}
        self._rests_until = None
        self._is_stopping = threading.Event()
        self._thread = threading.Thread(target=self._run, daemon=True)

    @property
    def is_on(self):
        """Whether this home can send emails."""
        return self.mailbox is not None

    def start(self):
        """Starts the thread, if there is a mailbox."""
        if self.is_on:
            self._thread.start()

    def stop(self):
        """Stops the thread after the mail it is busy with."""
        self._is_stopping.set()
        if self._thread.is_alive():
            self._thread.join()

    def _run(self):
        """Works until stop() is called."""
        while not self._is_stopping.wait(SECONDS_BETWEEN_LOOKS):
            self.send_all()

    def send_all(self):
        """Sends everyone the reminders that are due."""
        if self._rests_until is not None and self.clock() < self._rests_until:
            return
        for person in self.people.everyone():
            try:
                self._send_due(person.id)
            except MailDown as problem:
                log("email_reminder_not_sent", problem=str(problem))
                self._rests_until = self.clock() + REST_AFTER_PROBLEM
                return
            except Exception as error:  # One person's reminders must not stop the others'.
                log("email_reminders_failed", user=hide_id(person.id), error=type(error).__name__)

    def _send_due(self, user_id):
        """Sends one person what is due and wasn't sent yet."""
        if not self.auth.is_owner(user_id):
            return
        now = self.clock()
        settings = self.people.settings(user_id)
        for reminder in self._list_next(user_id, settings.time_zone, now):
            if self._is_stopping.is_set():
                return
            is_due = now - LATEST < reminder.at <= now
            if not is_due or self.sent.has(user_id, reminder):
                continue
            subject, text = write_mail(reminder, settings)
            self.mailbox.send(user_id.removeprefix("u_"), subject, text)
            self.sent.add(user_id, reminder)
            log("email_reminder_sent", user=hide_id(user_id))

    def _list_next(self, user_id, time_zone, now):
        """Returns the reminders around now. Goes through the events only after a
        change, or when an hour is over."""
        newest_change = self.changes.latest_for(user_id)
        last_look = self._last_looks.get(user_id)
        if last_look is not None:
            seen_change, looked_at, reminders = last_look
            if seen_change == newest_change and now - looked_at < TIME_BETWEEN_FULL_LOOKS:
                return reminders
        self.sent.forget_before(now - 2 * LATEST)
        reminders = self.finder.list(
            user_id, time_zone, now - LATEST, now + TIME_BETWEEN_FULL_LOOKS)
        self._last_looks[user_id] = (newest_change, now, reminders)
        return reminders
