"""The guest's side, and the answers that come back.

A message from elsewhere is a stranger's words. What it may change depends on who
sent it: an event only by its organizer, an answer only by that guest.
"""

import dataclasses

from ..ical.guests import (
    read_guests,
    read_organizer,
    without_people,
    write_guest,
    write_organizer,
)
from ..ical.reader import CannotRead, EventReader
from ..ical.texts import read_text
from ..repeats import read_time
from ..store.guests import Invitation
from ..store.importer import make_uid
from .message import read_message

# Google sends what its users do in the name of this address.
GOOGLE_SENDER = "calendar-notification@google.com"

LONGEST_NOTE = 500
ANSWER_NOTES = {"accepted": "Yes", "tentative": "Maybe", "declined": "No", "needs_action": "No answer"}


@dataclasses.dataclass(frozen=True)
class Delivery:
    """How a message came. my_address is the address that it went to.

    is_verified is True when the sender's mail server vouched for sender.
    may_add is True when it may put a new event in the calendar."""

    sender: str
    my_address: str
    is_verified: bool
    may_add: bool


class Invitations:
    """Puts messages from other calendars into those of the people here."""

    def __init__(self, database, calendars, events, importer, people):
        self.database = database
        self.calendars = calendars
        self.events = events
        self.importer = importer
        self.people = people

    def receive(self, user_id, text, delivery):
        """Applies a message. Returns (what it did, event id or None).

        What it did is added, updated, cancelled, answered, or ignored. Raises
        CannotRead."""
        message = read_message(text)
        with self.database.transaction():
            if message.method in ("REPLY", "COUNTER"):
                return self._take_answer(user_id, message, delivery)
            row = self.find_event(user_id, message)
            if row is None:
                return self._add(user_id, message, delivery)
            return self._update(user_id, row, message, delivery)

    def look(self, user_id, text):
        """Returns what a message says, as in the API, and how the person's event is
        now. Raises CannotRead."""
        message = read_message(text)
        zone_finder = message.make_zone_finder(self.people.settings(user_id).time_zone)
        event = EventReader(zone_finder).read(message.main_block).event
        row = self.find_event(user_id, message)
        invitation = self.events.guests.find_invitation(row["id"]) if row else None
        is_there = row is not None and row["deleted_at"] is None
        return {
            "method": message.method,
            "title": event.title,
            "location": event.location,
            "all_day": event.all_day,
            "start": event.start,
            "end": event.end,
            "time_zone": event.time_zone,
            "rrule": event.rrule,
            "organizer": _describe_organizer(message.main_block),
            "guests": [dataclasses.asdict(guest) for guest in read_guests(message.main_block)],
            "event_id": row["id"] if is_there else None,
            "my_answer": invitation.my_answer if invitation and is_there else None,
            "is_outdated": invitation is not None and message.sequence < invitation.sequence,
        }

    def find_event(self, user_id, message):
        """Returns the row of a message's event in the person's own calendars, or
        None."""
        # Someone who is invited to one occurrence only has just that.
        for uid in (message.uid, make_uid(message.main_block)):
            for row in self.events.origins.list_by_uid(uid):
                is_own = self.calendars.role_for(user_id, row["calendar_id"]) == "owner"
                if is_own and self._is_changeable(user_id, row["calendar_id"]):
                    return row
        return None

    def _is_changeable(self, user_id, calendar_id):
        """Returns whether a calendar holds events of its own."""
        return self.calendars.get(user_id, calendar_id).kind == "own"

    def _add(self, user_id, message, delivery):
        """Puts a new event in the person's first calendar."""
        organizer = read_organizer(message.main_block)
        if message.method != "REQUEST" or organizer is None or not delivery.may_add:
            return "ignored", None
        if organizer.address == delivery.my_address:
            return "ignored", None
        calendar = self._find_first_calendar(user_id)
        event_id = self._write(user_id, calendar.id, message)
        self._keep_invitation(event_id, message, organizer, delivery.my_address, None)
        return "added", event_id

    def _find_first_calendar(self, user_id):
        """Returns the calendar that invitations go to."""
        time_zone = self.people.settings(user_id).time_zone
        for calendar in self.calendars.list(user_id, time_zone):
            if calendar.role == "owner" and calendar.kind == "own":
                return calendar
        raise CannotRead("There is no calendar to put it in.")

    def _write(self, user_id, calendar_id, message):
        """Saves the event of a REQUEST. Returns its id."""
        zone_finder = message.make_zone_finder(self.people.settings(user_id).time_zone)
        return self.importer.save_invitation(user_id, calendar_id, message.blocks, zone_finder)

    def _update(self, user_id, row, message, delivery):
        """Changes or cancels an event that is there."""
        event_id = row["id"]
        invitation = self.events.guests.find_invitation(event_id)
        organizer = self.events.guests.find_organizer(event_id)
        is_organized_here = invitation is not None and invitation.organizer_id is not None
        if organizer is None or is_organized_here or row["deleted_at"] is not None:
            return "ignored", event_id
        if not _may_speak_for(organizer.address, message, delivery):
            return "ignored", event_id
        if invitation is not None and message.sequence < invitation.sequence:
            return "ignored", event_id
        if message.method == "CANCEL" and not message.is_about_occurrences:
            self._cancel(row)
        elif message.is_about_occurrences and self.events.read(row).rrule is not None:
            self._write_occurrences(user_id, row, message)
            return ("cancelled" if message.method == "CANCEL" else "updated"), event_id
        elif message.method == "REQUEST":
            self._write(user_id, row["calendar_id"], message)
        else:
            self._cancel(row)
        self._keep_invitation(event_id, message, organizer, delivery.my_address, invitation)
        return ("cancelled" if message.method == "CANCEL" else "updated"), event_id

    def _cancel(self, row):
        """Shows an event as cancelled. It stays, so that the person notices."""
        event = self.events.read(row)
        cancelled_event = dataclasses.replace(event, status="cancelled", busy=False)
        next_version = self.events.make_next_version(row, cancelled_event)
        if next_version is not None:
            self.events.write(*next_version)
        # The same invitation can come again, and then it counts.
        self.events.origins.forget_content(event.id)

    def _write_occurrences(self, user_id, row, message):
        """Changes some occurrences of a series."""
        zone_finder = message.make_zone_finder(self.people.settings(user_id).time_zone)
        for block in message.blocks:
            self.importer.save_invited_occurrence(row, block, zone_finder, message.method == "CANCEL")

    def _keep_invitation(self, event_id, message, organizer, my_address, earlier):
        """Keeps who invited whom. An answer that was given here stays, unless the
        organizer knows another one."""
        my_guest = _find_guest(message.main_block, my_address)
        if earlier is not None:
            my_address = earlier.my_address
            my_guest = _find_guest(message.main_block, my_address)
        answer = my_guest.answer if my_guest else "needs_action"
        is_reply_due = False
        if answer == "needs_action" and earlier is not None:
            answer = earlier.my_answer
            is_reply_due = earlier.is_reply_due
        self.events.guests.save_invitation(event_id, Invitation(
            None, organizer, my_address, answer, is_reply_due, message.sequence))
        self.write_my_answer(event_id, my_address, answer)

    def write_my_answer(self, event_id, my_address, answer):
        """Writes the person's answer into the guest list of an event."""
        extra = self.events.origins.read_extra(event_id)
        organizer = read_organizer(extra)
        lines = [write_organizer(organizer)] if organizer else []
        for guest in read_guests(extra):
            if guest.address == my_address:
                guest = dataclasses.replace(guest, answer=answer or "needs_action")
            lines.append(write_guest(guest))
        self.events.origins.replace_extra(event_id, without_people(extra) + lines)

    def _take_answer(self, user_id, message, delivery):
        """Keeps what a guest answered."""
        row = self._find_organized(user_id, message.uid)
        if row is None:
            return "ignored", None
        answers = read_guests(message.main_block)
        if len(answers) != 1 or not _may_speak_for(answers[0].address, message, delivery):
            return "ignored", None
        for saved in self.events.guests.list_saved(row["id"]):
            if saved.guest.address == answers[0].address and not saved.is_removed:
                guest = self._with_answer(saved.guest, answers[0].answer, row, message)
                self.events.guests.save_guest(row["id"], guest)
                return "answered", row["id"]
        return "ignored", None

    def _find_organized(self, user_id, uid):
        """Returns the row of an event that the person organizes, or None."""
        for row in self.events.origins.list_by_uid(uid):
            invitation = self.events.guests.find_invitation(row["id"])
            if invitation is not None and invitation.organizer_id == user_id:
                return row
        return None

    def _with_answer(self, guest, answer, row, message):
        """Returns a guest with their answer. One about a single occurrence, or with
        another time, goes into their note."""
        comment = read_text(message.read_word("COMMENT")).strip()
        note = comment
        if message.method == "COUNTER":
            note = f"Asks for {self._describe_time(row, message)}. {comment}".strip()
        elif message.is_about_occurrences:
            note = f"{ANSWER_NOTES[answer]} for {self._describe_time(row, message)}. {comment}".strip()
        else:
            guest = dataclasses.replace(guest, answer=answer)
        return dataclasses.replace(guest, note=note[:LONGEST_NOTE])

    def _describe_time(self, row, message):
        """Returns the time in a message, like "11 Jan 2027, 09:00"."""
        series = self.events.read(row)
        default_zone = series.time_zone or "UTC"
        event = EventReader(message.make_zone_finder(default_zone)).read(message.main_block).event
        start = read_time(event.start)
        words = f"{start.day} {start:%b %Y}"
        return words if event.all_day else f"{words}, {start:%H:%M}"


def _describe_organizer(block):
    """Returns the organizer in the lines of an event as the API has one, or None."""
    organizer = read_organizer(block)
    return dataclasses.asdict(organizer) if organizer else None


def _find_guest(block, address):
    """Returns the Guest with an address in the lines of an event, or None."""
    for guest in read_guests(block):
        if guest.address == address:
            return guest
    return None


def _may_speak_for(address, message, delivery):
    """Returns whether a message really is from someone: from their address, or
    from Google in their name. An event can only change on a proven sender."""
    is_proven = delivery.is_verified or message.method in ("REPLY", "COUNTER")
    if delivery.sender == address:
        return is_proven
    if delivery.sender != GOOGLE_SENDER or not delivery.is_verified:
        return False
    return _find_author(message) == address


def _find_author(message):
    """Returns the address that a message says it is from, or None. Google sends for
    all of its users, and each can only write as themselves."""
    if message.method in ("REPLY", "COUNTER"):
        guests = read_guests(message.main_block)
        return guests[0].address if len(guests) == 1 else None
    organizer = read_organizer(message.main_block)
    return organizer.address if organizer else None
