"""Splits an iCalendar file into its events, and those into lines.

The splitting is done here and not by the library, so that one broken event
can't spoil a whole file, and each event is read by itself.
"""

import dataclasses

from icalendar.parser import Contentline, Contentlines

CALENDAR = "VCALENDAR"
EVENT = "VEVENT"
TIME_ZONE = "VTIMEZONE"
ALARM = "VALARM"


class NotACalendar(ValueError):
    """The text is not an iCalendar file."""


@dataclasses.dataclass(frozen=True)
class Line:
    """One property, like DTSTART;TZID=Europe/Paris:20261225T140000."""

    name: str
    params: dict
    value: str
    text: str


@dataclasses.dataclass
class CalendarFile:
    """What is in a file. The lines are still text."""

    lines: list
    events: list
    time_zones: list


def split_file(text):
    """Returns the CalendarFile in a text."""
    file = CalendarFile([], [], [])
    blocks = {EVENT: file.events, TIME_ZONE: file.time_zones}
    open_names = []
    block = []
    found_calendar = False
    for line in Contentlines.from_ical(text):
        keyword, _colon, name = line.partition(":")
        keyword = keyword.strip().upper()
        name = name.strip().upper()
        if keyword == "BEGIN" and name == CALENDAR:
            found_calendar = True
            open_names = [CALENDAR]
        elif keyword == "BEGIN" and len(open_names) > 0:
            # Without its END, an event stops where the next one begins.
            if name == EVENT:
                open_names = [CALENDAR]
            if len(open_names) == 1:
                block = []
            else:
                block.append(line)
            open_names.append(name)
        elif keyword == "END" and name in open_names:
            depth = open_names.index(name)
            del open_names[depth:]
            if depth == 1 and name in blocks:
                blocks[name].append(block)
            elif depth > 1:
                block.append(line)
        elif len(open_names) == 1:
            file.lines.append(line)
        elif open_names:
            block.append(line)
    if not found_calendar:
        raise NotACalendar()
    return file


def read_lines(lines):
    """Returns the lines as Lines. A line that is not valid is left out."""
    parsed_lines = []
    for text in lines:
        try:
            name, params, value = Contentline(text).raw_parts()
        except ValueError:
            continue
        parsed_lines.append(Line(name.upper(), dict(params), value, str(text)))
    return parsed_lines


def split_alarms(lines):
    """Returns (the lines of an event itself, the lines of each of its alarms)."""
    own_lines = []
    alarms = []
    open_name = None
    for line in lines:
        keyword, _colon, name = line.partition(":")
        keyword = keyword.strip().upper()
        name = name.strip().upper()
        if open_name is None and keyword == "BEGIN":
            open_name = name
            alarm = []
        elif open_name is None:
            own_lines.append(line)
        elif keyword == "END" and name == open_name:
            if name == ALARM:
                alarms.append(alarm)
            open_name = None
        else:
            alarm.append(line)
    return own_lines, alarms


def first_by_name(lines):
    """Returns the first Line of each name."""
    found = {}
    for line in lines:
        found.setdefault(line.name, line)
    return found
