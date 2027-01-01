"""The guests and the organizer of an event, in the lines of a file."""

import re

from ..models import Guest, Organizer
from .parts import read_lines

ANSWERS_IN_FILES = {
    "needs_action": "NEEDS-ACTION",
    "accepted": "ACCEPTED",
    "tentative": "TENTATIVE",
    "declined": "DECLINED",
}
ANSWERS = {word: answer for answer, word in ANSWERS_IN_FILES.items()}

PEOPLE_PROPERTIES = ("ATTENDEE", "ORGANIZER")
MAIL_START = "mailto:"

# These would end the quotes around a name, or its line.
NOT_IN_A_NAME = re.compile(r'["\x00-\x1f\x7f]')
ADDRESS = re.compile(r"[^\s@<>,;:\"\x00-\x1f\x7f]+@[^\s@<>,;:\"\x00-\x1f\x7f]+")
LONGEST_ADDRESS = 254


def is_address(text):
    """Returns whether a text is an email address that a line can hold."""
    return len(text) <= LONGEST_ADDRESS and ADDRESS.fullmatch(text) is not None


def read_guests(lines):
    """Returns the Guests in the lines of an event. Rooms are left out."""
    guests = {}
    for line in read_lines(lines):
        if line.name != "ATTENDEE" or _param(line, "CUTYPE").upper() in ("ROOM", "RESOURCE"):
            continue
        address = read_address(line)
        if address is None:
            continue
        answer = ANSWERS.get(_param(line, "PARTSTAT").upper(), "needs_action")
        is_optional = _param(line, "ROLE").upper() in ("OPT-PARTICIPANT", "NON-PARTICIPANT")
        guests[address] = Guest(address, _name_of(line, address), is_optional, answer)
    return list(guests.values())


def read_organizer(lines):
    """Returns the Organizer in the lines of an event, or None."""
    for line in read_lines(lines):
        address = read_address(line) if line.name == "ORGANIZER" else None
        if address is not None:
            return Organizer(address, _name_of(line, address))
    return None


def read_address(line):
    """Returns the email address of a guest or an organizer, or None."""
    value = line.value.strip()
    if value[:len(MAIL_START)].lower() == MAIL_START:
        value = value[len(MAIL_START):]
    address = value.strip().lower()
    return address if is_address(address) else None


def write_guest(guest):
    """Returns the line of a guest."""
    role = "OPT-PARTICIPANT" if guest.is_optional else "REQ-PARTICIPANT"
    answer = ANSWERS_IN_FILES[guest.answer]
    return (
        f"ATTENDEE;{_write_name(guest.name)}CUTYPE=INDIVIDUAL;ROLE={role};PARTSTAT={answer};"
        f"RSVP=TRUE:{MAIL_START}{guest.address}")


def write_organizer(organizer):
    """Returns the line of an organizer."""
    name = _write_name(organizer.name).removesuffix(";")
    start = f"ORGANIZER;{name}" if name else "ORGANIZER"
    return f"{start}:{MAIL_START}{organizer.address}"


def without_people(lines):
    """Returns the lines that are not about guests or the organizer."""
    people_starts = tuple(name + end for name in PEOPLE_PROPERTIES for end in (":", ";"))
    return [line for line in lines if not line.upper().startswith(people_starts)]


def _write_name(name):
    """Returns the CN of a person, or nothing for one without a name."""
    clean_name = NOT_IN_A_NAME.sub(" ", name).strip()
    return f'CN="{clean_name}";' if clean_name else ""


def _name_of(line, address):
    """Returns the name on a line. Many apps repeat the address there."""
    name = " ".join(_param(line, "CN").split())[:200]
    return "" if name.lower() == address else name


def _param(line, name):
    """Returns one parameter of a line as text, or an empty one."""
    value = line.params.get(name, "")
    return value if isinstance(value, str) else " ".join(value)
