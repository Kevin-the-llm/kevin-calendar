"""Who is invited to an event, who invites, and what they answered.

The guests of a series count for all of its occurrences, so event_id is always
the series, or an event that doesn't repeat.
"""

import dataclasses

from ..ical.guests import read_guests, read_organizer, without_people
from ..models import Guest, Organizer

ANSWERS = ("accepted", "tentative", "declined")


class NotTheOrganizer(Exception):
    """Only the one who invites can change the guests, or send to them."""


@dataclasses.dataclass(frozen=True)
class SavedGuest:
    """A guest with what the store knows about sending to them."""

    guest: Guest
    is_removed: bool
    sent_key: str | None


@dataclasses.dataclass(frozen=True)
class Invitation:
    """What is known about an event that has guests.

    organizer_id is None when the organizer is not from here. my_address is the
    one that was invited, or that the invitations come from."""

    organizer_id: str | None
    organizer: Organizer
    my_address: str
    my_answer: str | None = None
    is_reply_due: bool = False
    sequence: int = 0
    sent_key: str | None = None


class GuestStore:
    """Reads and writes the guests and invitations tables."""

    def __init__(self, database, changes, origins):
        self.database = database
        self.changes = changes
        self.origins = origins

    def find_invitation(self, event_id):
        """Returns the Invitation of an event, or None."""
        row = self.database.row("SELECT * FROM invitations WHERE event_id = ?", (event_id,))
        if row is None:
            return None
        data = self.database.open_json(row["data"], _invitation_place(event_id))
        return Invitation(
            organizer_id=row["organizer_id"],
            organizer=Organizer(**data["organizer"]),
            my_address=data["my_address"],
            my_answer=row["my_answer"],
            is_reply_due=bool(row["is_reply_due"]),
            sequence=row["sequence"],
            sent_key=row["sent_key"])

    def save_invitation(self, event_id, invitation):
        """Writes the Invitation of an event over the one it has."""
        data = {"organizer": dataclasses.asdict(invitation.organizer), "my_address": invitation.my_address}
        self.database.execute(
            "INSERT OR REPLACE INTO invitations "
            "(event_id, organizer_id, my_answer, is_reply_due, sequence, sent_key, data) "
            "VALUES (?, ?, ?, ?, ?, ?, ?)",
            (event_id, invitation.organizer_id, invitation.my_answer, invitation.is_reply_due,
             invitation.sequence, invitation.sent_key,
             self.database.seal_json(data, _invitation_place(event_id))))
        self.changes.add_events(event_id)

    def list(self, event_id):
        """Returns the Guests of an event, also of one from elsewhere."""
        saved_guests = [saved.guest for saved in self.list_saved(event_id) if not saved.is_removed]
        return saved_guests or read_guests(self.origins.read_extra(event_id))

    def find_organizer(self, event_id):
        """Returns the Organizer of an event, or None."""
        invitation = self.find_invitation(event_id)
        if invitation is not None:
            return invitation.organizer
        return read_organizer(self.origins.read_extra(event_id))

    def list_saved(self, event_id):
        """Returns the SavedGuests of an event that someone here organizes."""
        rows = self.database.rows("SELECT * FROM guests WHERE event_id = ? ORDER BY position", (event_id,))
        saved_guests = []
        for row in rows:
            data = self.database.open_json(row["data"], _guest_place(event_id, row["address_key"]))
            saved_guests.append(SavedGuest(Guest(**data), bool(row["is_removed"]), row["sent_key"]))
        return saved_guests

    def set(self, person, event_id, guests):
        """Gives an event these guests. Raises NotTheOrganizer.

        Someone who stays keeps their answer. Nobody is told yet."""
        with self.database.transaction():
            invitation = self.find_invitation(event_id)
            if invitation is None:
                self._require_no_other_organizer(person, event_id)
                address = person.id.removeprefix("u_")
                invitation = Invitation(person.id, Organizer(address, person.name), address)
                self.save_invitation(event_id, invitation)
            elif invitation.organizer_id != person.id:
                raise NotTheOrganizer()
            earlier_guests = self._list_earlier(event_id)
            # From now on these count, and not the ones of the file it came from.
            self.origins.replace_extra(event_id, without_people(self.origins.read_extra(event_id)))
            self.database.execute("DELETE FROM guests WHERE event_id = ?", (event_id,))
            for position, guest in enumerate(guests):
                saved = earlier_guests.pop(guest.address, SavedGuest(guest, False, None))
                kept_guest = dataclasses.replace(
                    guest, name=guest.name or saved.guest.name, answer=saved.guest.answer, note=saved.guest.note)
                self._insert(event_id, position, SavedGuest(kept_guest, False, saved.sent_key))
            for saved in earlier_guests.values():
                if saved.sent_key is not None:
                    self._insert(event_id, len(guests), dataclasses.replace(saved, is_removed=True))
            self.changes.add_events(event_id)

    def _require_no_other_organizer(self, person, event_id):
        """An event from a file can have an organizer who is someone else."""
        organizer = read_organizer(self.origins.read_extra(event_id))
        if organizer is not None and organizer.address != person.id.removeprefix("u_"):
            raise NotTheOrganizer()

    def _list_earlier(self, event_id):
        """Returns the SavedGuests that an event has until now, by address."""
        saved_guests = self.list_saved(event_id)
        if not saved_guests:
            guests = read_guests(self.origins.read_extra(event_id))
            saved_guests = [SavedGuest(guest, False, None) for guest in guests]
        return {saved.guest.address: saved for saved in saved_guests}

    def save_guest(self, event_id, guest):
        """Writes what a guest answered."""
        address_key = self._blind_address(guest.address)
        self.database.execute(
            "UPDATE guests SET data = ? WHERE event_id = ? AND address_key = ?",
            (self._seal(event_id, address_key, guest), event_id, address_key))
        self.changes.add_events(event_id)

    def note_sent(self, event_id, addresses, sent_key):
        """Keeps what these guests were sent. None means that they know they are
        not invited any more."""
        for address in addresses:
            values = (event_id, self._blind_address(address))
            if sent_key is None:
                self.database.execute(
                    "DELETE FROM guests WHERE event_id = ? AND address_key = ? AND is_removed", values)
            self.database.execute(
                "UPDATE guests SET sent_key = ? WHERE event_id = ? AND address_key = ?", (sent_key, *values))
        self.changes.add_events(event_id)

    def note_import(self, user_id, event_id, extra):
        """Keeps the answer that a file has for the person, if they are a guest in
        it. One that they gave here stays."""
        if self.find_invitation(event_id) is not None:
            return
        address = user_id.removeprefix("u_")
        organizer = read_organizer(extra)
        if organizer is None or organizer.address == address:
            return
        for guest in read_guests(extra):
            if guest.address == address:
                self.save_invitation(event_id, Invitation(None, organizer, address, guest.answer))

    def copy(self, old_event_id, new_event_id):
        """Gives a new series the guests of the one it was split from. They hear
        about it as about a new event."""
        invitation = self.find_invitation(old_event_id)
        if invitation is None or invitation.organizer_id is None:
            return
        self.save_invitation(new_event_id, dataclasses.replace(invitation, sequence=0, sent_key=None))
        for position, saved in enumerate(self.list_saved(old_event_id)):
            if not saved.is_removed:
                self._insert(new_event_id, position, dataclasses.replace(saved, sent_key=None))

    def _insert(self, event_id, position, saved):
        """Writes a new row."""
        address_key = self._blind_address(saved.guest.address)
        self.database.execute(
            "INSERT INTO guests (event_id, address_key, position, is_removed, sent_key, data) "
            "VALUES (?, ?, ?, ?, ?, ?)",
            (event_id, address_key, position, saved.is_removed, saved.sent_key,
             self._seal(event_id, address_key, saved.guest)))

    def _seal(self, event_id, address_key, guest):
        """Encrypts what is known about a guest."""
        return self.database.seal_json(dataclasses.asdict(guest), _guest_place(event_id, address_key))

    def _blind_address(self, address):
        """Returns the token of an address."""
        return self.database.keyring.blind("guest", address)


def _guest_place(event_id, address_key):
    """Returns where a guest's sealed data lives."""
    return f"guests:{event_id}:{address_key}:data"


def _invitation_place(event_id):
    """Returns where the sealed data of an invitation lives."""
    return f"invitations:{event_id}:data"
