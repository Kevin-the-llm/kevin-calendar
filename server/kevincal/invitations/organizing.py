"""The organizer's side: tells guests about an event."""

import dataclasses
import datetime

from ..ical.writer import write_invitation
from ..kevin_mail import MailDown
from ..models import Organizer
from ..store.calendars import NotFound
from ..store.guests import NotTheOrganizer
from .outgoing import OutgoingMail, write_message
from .words import write_cancellation_mail, write_invitation_mail

# Any fixed moment: the time of writing must not make an event look changed.
SAME_MOMENT = datetime.datetime(2000, 1, 1, tzinfo=datetime.UTC)
CANCELLED = "cancelled"


@dataclasses.dataclass(frozen=True)
class DueGuests:
    """Who doesn't know yet how an event is now."""

    to_invite: list
    to_cancel: list
    content_key: str

    @property
    def count(self):
        """How many people there are to tell."""
        return len(self.to_invite) + len(self.to_cancel)


class GuestList:
    """Sends invitations, updates and cancellations."""

    def __init__(self, database, events, exporter, home_guests, kevin_mail):
        self.database = database
        self.events = events
        self.exporter = exporter
        self.home_guests = home_guests
        self.kevin_mail = kevin_mail

    def count_due(self, event_id):
        """Returns how many guests don't know yet how an event is now."""
        invitation = self.events.guests.find_invitation(event_id)
        if invitation is None or invitation.organizer_id is None:
            return 0
        return self._find_due(event_id).count

    def _find_due(self, event_id):
        """Returns the DueGuests of an event that someone here organizes."""
        row = self.database.row("SELECT deleted_at FROM events WHERE id = ?", (event_id,))
        is_deleted = row["deleted_at"] is not None
        content_key = self._make_content_key(event_id)
        to_invite = []
        to_cancel = []
        for saved in self.events.guests.list_saved(event_id):
            if is_deleted or saved.is_removed:
                if saved.sent_key is not None:
                    to_cancel.append(saved.guest)
            elif saved.sent_key != content_key:
                to_invite.append(saved.guest)
        return DueGuests(to_invite, to_cancel, CANCELLED if is_deleted else content_key)

    def _make_content_key(self, event_id):
        """Returns a token of all that an invitation says about an event."""
        file_events = self.exporter.list_for_guests(event_id, sequence=0)
        text = write_invitation("REQUEST", file_events, SAME_MOMENT).decode()
        return self.database.keyring.blind("invitation", text)

    def send(self, person, token, event_id):
        """Tells every guest who doesn't know yet how an event is now.

        Raises MailDown or MaybeSent. Who was told before that stays told."""
        row = self.events.find_row(person.id, event_id)
        event = self.events.read(row)
        invitation = self.events.guests.find_invitation(event_id)
        if invitation is None:
            raise NotFound()
        if invitation.organizer_id != person.id:
            raise NotTheOrganizer()
        due = self._find_due(event_id)
        if due.count == 0:
            return
        if self._has_guests_elsewhere(event_id):
            invitation = self._use_mailbox(token, invitation)
        if invitation.sent_key not in (None, due.content_key):
            invitation = dataclasses.replace(invitation, sequence=invitation.sequence + 1)
        # Saved first, so a second try has the same number as the first.
        invitation = dataclasses.replace(invitation, sent_key=due.content_key)
        self.events.guests.save_invitation(event_id, invitation)
        sender = _Sender(self, person, token, event_id, event, invitation)
        sender.send("CANCEL", due.to_cancel, None)
        sender.send("REQUEST", due.to_invite, due.content_key)
        if due.to_cancel:
            # Someone who is invited again has to get more than a repeated message.
            self.events.guests.save_invitation(
                event_id, dataclasses.replace(invitation, sequence=invitation.sequence + 1))

    def _has_guests_elsewhere(self, event_id):
        """Returns whether some of the guests, also former ones, need an email."""
        for saved in self.events.guests.list_saved(event_id):
            if not self.home_guests.is_at_home(saved.guest.address):
                return True
        return False

    def _use_mailbox(self, token, invitation):
        """Returns the invitation as it comes from the person's mailbox. Answers go
        to the address that it has the first time, so that one stays."""
        if self.kevin_mail is None:
            raise MailDown("This home server has no Kevin Email to send invitations with.")
        _account_id, address = self.kevin_mail.find_account(token, invitation.my_address)
        if address == invitation.my_address or invitation.sent_key is not None:
            return invitation
        organizer = Organizer(address, invitation.organizer.name)
        return dataclasses.replace(invitation, organizer=organizer, my_address=address)


class _Sender:
    """Sends the messages about one event in its present state."""

    def __init__(self, guest_list, person, token, event_id, event, invitation):
        self.guest_list = guest_list
        self.person = person
        self.token = token
        self.event_id = event_id
        self.event = event
        self.invitation = invitation

    def send(self, method, guests, sent_key):
        """Sends one message to these guests: at home directly, to others by email."""
        home_guests = self.guest_list.home_guests
        at_home = [guest for guest in guests if home_guests.is_at_home(guest.address)]
        elsewhere = [guest for guest in guests if not home_guests.is_at_home(guest.address)]
        for guest in at_home:
            home_guests.deliver(self._write(method, [guest]), self.invitation.organizer, guest)
            self._note_sent([guest], sent_key)
        if elsewhere:
            self._send_mail(method, elsewhere)
            self._note_sent(elsewhere, sent_key)

    def _note_sent(self, guests, sent_key):
        """Keeps what these guests know now."""
        store = self.guest_list.events.guests
        with self.guest_list.database.transaction():
            store.note_sent(self.event_id, [guest.address for guest in guests], sent_key)

    def _write(self, method, cancelled_guests):
        """Returns the message. Only a cancellation names just those it is for."""
        file_events = self.guest_list.exporter.list_for_guests(self.event_id, self.invitation.sequence)
        guests = self.guest_list.events.guests.list(self.event_id)
        if method == "CANCEL":
            guests = cancelled_guests
            # The changed occurrences go along with their series.
            file_events = [
                dataclasses.replace(
                    file_events[0], event=dataclasses.replace(file_events[0].event, status="cancelled"))]
        now = datetime.datetime.now(datetime.UTC)
        return write_message(method, file_events, self.invitation.organizer, guests, now)

    def _send_mail(self, method, guests):
        """Sends one email to all of these guests."""
        guest_list = self.guest_list
        is_update = self.invitation.sequence > 0
        if method == "CANCEL":
            subject, text = write_cancellation_mail(self.event, self.invitation.organizer)
        else:
            subject, text = write_invitation_mail(self.event, self.invitation.organizer, is_update)
        mail = OutgoingMail(guests, subject, text, method, self._write(method, guests))
        account_id, _address = guest_list.kevin_mail.find_account(self.token, self.invitation.my_address)
        guest_list.kevin_mail.send(self.token, account_id, mail, self._make_key(method, guests))

    def _make_key(self, method, guests):
        """Returns the same key for the same message, so a second try can't send it
        twice."""
        addresses = sorted(guest.address for guest in guests)
        parts = [self.event_id, method, str(self.invitation.sequence), self.invitation.sent_key, *addresses]
        return "invitation-" + self.guest_list.database.keyring.blind("send", "\n".join(parts))
