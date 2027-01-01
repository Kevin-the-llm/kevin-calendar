"""Writes a calendar as an iCalendar file."""

import dataclasses
import datetime
import functools

from icalendar import Timezone
from icalendar.parser import Contentline

from ..models import Calendar, Event
from ..repeats import read_time
from ..times import format_utc
from .alarms import write_alarms
from .colours import WORDS_IN_FILES
from .rules import write_file_rule
from .texts import write_text

PRODUCT = "-//Kevin Calendar//EN"
FILE_DAY = "%Y%m%d"
FILE_CLOCK_TIME = "%Y%m%dT%H%M%S"

# Long enough for what repeats without an end.
ZONES_UNTIL = datetime.date(2045, 1, 1)


@dataclasses.dataclass
class FileEvent:
    """An event as it goes into a file. reminders are the ones that ring, or None
    to say nothing about them. has_own_reminders is None to not say whose they are."""

    event: Event
    uid: str
    reminders: list | None
    has_own_reminders: bool | None
    extra: list
    series: Event | None = None


def write_calendar(calendar: Calendar, file_events, now):
    """Returns the bytes of a file with these events in it. now is a UTC datetime."""
    lines = [
        "BEGIN:VCALENDAR",
        f"PRODID:{PRODUCT}",
        "VERSION:2.0",
        "CALSCALE:GREGORIAN",
        f"X-WR-CALNAME:{write_text(calendar.name)}",
        f"X-WR-CALDESC:{write_text(calendar.description)}",
        f"X-WR-TIMEZONE:{calendar.time_zone}",
        f"COLOR:{WORDS_IN_FILES[calendar.colour]}",
    ]
    return _write_file(lines, file_events, now)


def write_object(file_events, now):
    """Returns the bytes of a file with one event and its changed occurrences, as
    CalDAV wants it. now is a UTC datetime."""
    lines = ["BEGIN:VCALENDAR", f"PRODID:{PRODUCT}", "VERSION:2.0", "CALSCALE:GREGORIAN"]
    return _write_file(lines, file_events, now)


def _write_file(first_lines, file_events, now):
    """Returns the bytes of a file that begins with these lines."""
    pieces = [_write_lines(first_lines)]
    for zone, first_day in sorted(_list_zones(file_events).items()):
        pieces.append(_write_zone(zone, first_day))
    for file_event in file_events:
        pieces.append(_write_lines(_write_event(file_event, now)))
    pieces.append(_write_lines(["END:VCALENDAR"]))
    return b"".join(pieces)


@functools.lru_cache(maxsize=500)
def _write_zone(zone, first_day):
    """Returns the bytes of a time zone. They take long to work out, and another
    app can ask for many events one by one."""
    return Timezone.from_tzid(zone, first_date=first_day, last_date=ZONES_UNTIL).to_ical()


def _write_lines(lines):
    """Returns the lines in bytes, the long ones folded."""
    return b"".join(Contentline(line).to_ical() + b"\r\n" for line in lines)


def _list_zones(file_events):
    """Returns the zones of the events, each with the first day it is needed for."""
    first_days = {}
    for file_event in file_events:
        event = file_event.event
        day = read_time(event.start).date().replace(month=1, day=1)
        zones = {event.time_zone, event.end_time_zone}
        if file_event.series is not None:
            zones.add(file_event.series.time_zone)
        for zone in zones - {None}:
            first_days[zone] = min(day, first_days.get(zone, day))
    return first_days


def _write_event(file_event, now):
    """Returns the lines of one event."""
    event = file_event.event
    lines = [
        "BEGIN:VEVENT",
        f"UID:{write_text(file_event.uid)}",
        f"DTSTAMP:{_shorten_time(format_utc(now))}",
        # Other apps take a file's event for a newer one when this went up.
        f"SEQUENCE:{event.revision - 1}",
        _write_time("DTSTART", event.start, event.time_zone),
        _write_time("DTEND", event.end, event.end_time_zone or event.time_zone),
        f"SUMMARY:{write_text(event.title)}",
        f"STATUS:{event.status.upper()}",
        f"TRANSP:{'OPAQUE' if event.busy else 'TRANSPARENT'}",
    ]
    if file_event.series is not None:
        lines.append(_write_time("RECURRENCE-ID", event.recurrence_id, file_event.series.time_zone))
    if event.rrule is not None:
        lines.append(f"RRULE:{write_file_rule(event)}")
    for exdate in event.exdates:
        lines.append(_write_time("EXDATE", exdate, event.time_zone))
    for rdate in event.rdates:
        lines.append(_write_time("RDATE", rdate, event.time_zone))
    if event.description:
        lines.append(f"DESCRIPTION:{write_text(event.description)}")
    if event.location:
        lines.append(f"LOCATION:{write_text(event.location)}")
    if event.colour is not None:
        lines.append(f"COLOR:{WORDS_IN_FILES[event.colour]}")
    if event.visibility != "default":
        lines.append(f"CLASS:{event.visibility.upper()}")
    for text in file_event.extra:
        is_old_rule = text.upper().startswith(("RRULE", "RDATE", "EXDATE"))
        # The person gave the event a rule of their own since.
        if event.rrule is None or not is_old_rule:
            lines.append(text)
    if file_event.reminders is not None:
        lines += write_alarms(file_event.reminders, file_event.has_own_reminders, write_text(event.title))
    lines.append("END:VEVENT")
    return lines


def _write_time(name, text, time_zone):
    """Returns a property for a clock time in a zone, or for a day."""
    if "T" not in text:
        return f"{name};VALUE=DATE:{read_time(text).strftime(FILE_DAY)}"
    return f"{name};TZID={time_zone}:{read_time(text).strftime(FILE_CLOCK_TIME)}"


def _shorten_time(moment):
    """Writes 2026-12-25T13:00:00Z like a file does."""
    return moment.replace("-", "").replace(":", "")
