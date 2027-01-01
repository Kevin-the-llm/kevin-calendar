"""Reads an iTIP message: what someone's calendar says to another one."""

import dataclasses

from ..ical.files import find_uid
from ..ical.parts import NotACalendar, first_by_name, read_lines, split_file
from ..ical.reader import CannotRead
from ..ical.zones import ZoneFinder

MOST_BYTES = 1024 * 1024
METHODS = ("REQUEST", "CANCEL", "REPLY", "COUNTER")


@dataclasses.dataclass
class Message:
    """One message about one event. blocks are the lines of the event and of its
    changed occurrences."""

    method: str
    uid: str
    blocks: list
    zone_blocks: list

    def make_zone_finder(self, default_zone):
        """Returns what reads the zones of its times."""
        return ZoneFinder(self.zone_blocks, default_zone)

    @property
    def main_block(self):
        """The lines that say who takes part: those of the event, or of an
        occurrence when it is only about that."""
        for block in self.blocks:
            if "RECURRENCE-ID" not in _names_in(block):
                return block
        return self.blocks[0]

    @property
    def is_about_occurrences(self):
        """True when it says nothing about the whole series."""
        return "RECURRENCE-ID" in _names_in(self.main_block)

    def read_word(self, name):
        """Returns the value of a property of the event, or an empty text."""
        line = first_by_name(read_lines(self.main_block)).get(name)
        return line.value.strip() if line else ""

    @property
    def sequence(self):
        """How often the organizer has changed the event."""
        text = self.read_word("SEQUENCE")
        return int(text) if text.isascii() and text.isdecimal() and len(text) < 10 else 0


def read_message(text):
    """Returns the Message in a text. Raises CannotRead."""
    if len(text) > MOST_BYTES:
        raise CannotRead("This invitation is too large.")
    try:
        file = split_file(text)
    except (NotACalendar, ValueError):
        raise CannotRead("This is not an invitation.") from None
    method = first_by_name(read_lines(file.lines)).get("METHOD")
    method = method.value.strip().upper() if method else ""
    if method not in METHODS or not file.events:
        raise CannotRead("This is not an invitation.")
    uid = find_uid(file.events[0])
    if not uid:
        raise CannotRead("This invitation has no name for its event.")
    blocks = [block for block in file.events if find_uid(block) == uid]
    return Message(method, uid, blocks, file.time_zones)


def _names_in(block):
    """Returns the names of the properties in some lines."""
    return {line.name for line in read_lines(block)}
