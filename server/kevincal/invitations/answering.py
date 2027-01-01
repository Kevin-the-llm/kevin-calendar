"""A person here answers an invitation."""

import dataclasses
import datetime

from ..ical.texts import write_text
from ..kevin_mail import MailDown, MaybeSent
from ..logjson import log
from ..models import Guest
from ..store.calendars import NotFound
from .outgoing import OutgoingMail, write_message
from .words import write_answer_mail


class Answers:
    """Keeps answers, and tells the organizers."""

    def __init__(self, database, events, exporter, invitations, home_guests, kevin_mail):
        self.database = database
        self.events = events
        self.exporter = exporter
        self.invitations = invitations
        self.home_guests = home_guests
        self.kevin_mail = kevin_mail

    def answer(self, person, token, event_id, answer, note):
        """Keeps an answer and sends it. Returns whether the organizer knows it.

        The answer stays when it can't be sent, and the next try sends it."""
        mail = self.keep(person, event_id, answer, note)
        invitation = self.events.guests.find_invitation(event_id)
        organizer = invitation.organizer
        if self.home_guests.is_at_home(organizer.address):
            self.home_guests.deliver_answer(mail.ics, organizer, invitation.my_address)
        elif not self._send_mail(token, invitation, mail):
            return False
        self.note_sent(event_id)
        return True

    def keep(self, person, event_id, answer, note):
        """Keeps an answer. Returns the OutgoingMail for the organizer."""
        with self.database.transaction():
            event = self.events.get(person.id, event_id)
            self.events.require_changeable(person.id, event)
            invitation = self.events.guests.find_invitation(event_id)
            if invitation is None or invitation.organizer_id is not None:
                raise NotFound()
            invitation = dataclasses.replace(invitation, my_answer=answer, is_reply_due=True)
            self.events.guests.save_invitation(event_id, invitation)
            self.invitations.write_my_answer(event_id, invitation.my_address, answer)
            return self._write_mail(person, event, invitation, note)

    def note_sent(self, event_id):
        """Keeps that the organizer knows the answer."""
        with self.database.transaction():
            invitation = self.events.guests.find_invitation(event_id)
            self.events.guests.save_invitation(
                event_id, dataclasses.replace(invitation, is_reply_due=False))

    def _write_mail(self, person, event, invitation, note):
        """Returns the REPLY. It names only the one who answers."""
        me = Guest(invitation.my_address, person.name, answer=invitation.my_answer)
        [file_event, *_occurrences] = self.exporter.list_for_guests(event.id, invitation.sequence)
        comment = []
        if note:
            comment = [f"COMMENT:{write_text(note)}"]
        file_event = dataclasses.replace(file_event, extra=[*file_event.extra, *comment])
        now = datetime.datetime.now(datetime.UTC)
        ics = write_message("REPLY", [file_event], invitation.organizer, [me], now)
        subject, text = write_answer_mail(event, person.name, invitation.my_answer, note)
        organizer = Guest(invitation.organizer.address, invitation.organizer.name)
        return OutgoingMail([organizer], subject, text, "REPLY", ics)

    def _send_mail(self, token, invitation, mail):
        """Sends an answer by email. Returns whether that worked."""
        if self.kevin_mail is None:
            return False
        key = "answer-" + self.database.keyring.blind("send", mail.ics)
        try:
            account_id, _address = self.kevin_mail.find_account(token, invitation.my_address)
            self.kevin_mail.send(token, account_id, mail, key)
        except (MailDown, MaybeSent):
            log("answer_not_sent")
            return False
        return True
