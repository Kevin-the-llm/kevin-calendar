"""The messages that go out, and by which way."""

import dataclasses

from ..ical.guests import write_guest, write_organizer
from ..ical.writer import write_invitation


@dataclasses.dataclass(frozen=True)
class OutgoingMail:
    """An email with an iTIP message in it. to holds Guests."""

    to: list
    subject: str
    text: str
    method: str
    ics: str


def write_message(method, file_events, organizer, guests, now):
    """Returns the iTIP message about some FileEvents, as text."""
    people_lines = [write_organizer(organizer)]
    people_lines += [write_guest(guest) for guest in guests]
    addressed_events = []
    for file_event in file_events:
        addressed_events.append(dataclasses.replace(file_event, extra=file_event.extra + people_lines))
    return write_invitation(method, addressed_events, now).decode()
