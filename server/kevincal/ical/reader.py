"""Turns the lines of one event in a file into an Event."""

import dataclasses
import datetime
import re
import zoneinfo

from ..birthdays import BIRTHDAY, fits_birthday
from ..models import Event
from ..repeats import MOST_WITHIN_DAYS, is_cut_off, read_time, write_time
from ..times import ONE_DAY, utc_to_clock
from ..video import is_video_link
from .alarms import read_duration, read_reminders
from .colours import OWN_COLOUR_PROPERTY, read_colour, read_own_colour
from .parts import first_by_name, read_lines, split_alarms
from .rules import UnusualRule, read_file_rule, require_quick
from .texts import read_text, to_marked_text

LONGEST_TITLE = 1000
LONGEST_LOCATION = 1000
LONGEST_DESCRIPTION = 20000
MOST_CHARACTERS = 500_000
MOST_EXTRA_CHARACTERS = 50_000

# The same as what a person can type.
FIRST_YEAR = 1900
LAST_YEAR = 2200

UTC = "UTC"
FILE_TIME = re.compile(r"(\d{8})(?:T(\d{6})(Z?))?")

# For an event that has occurrences beside the first one, but no rule.
RULE_FOR_ONCE = "FREQ=DAILY;COUNT=1"

# Only our own files say that an event is a birthday.
KIND_PROPERTY = "X-KEVIN-KIND"

# Every other property is kept as it is, for the export.
KNOWN_PROPERTIES = {
    "UID", "DTSTAMP", "LAST-MODIFIED", "SEQUENCE", "DTSTART", "DTEND", "DURATION", "RECURRENCE-ID",
    "RRULE", "RDATE", "EXDATE", "SUMMARY", "DESCRIPTION", "LOCATION", "STATUS", "CLASS", "TRANSP",
    "COLOR", OWN_COLOUR_PROPERTY, "X-KEVIN-REMINDERS", KIND_PROPERTY, "X-KEVIN-BIRTH-YEAR",
}

# The standard's name, and the one that Google writes.
VIDEO_PROPERTIES = {"CONFERENCE", "X-GOOGLE-CONFERENCE"}

STATUSES = {"TENTATIVE": "tentative", "CANCELLED": "cancelled"}
VISIBILITIES = {"PUBLIC": "public", "PRIVATE": "private", "CONFIDENTIAL": "private"}


class CannotRead(ValueError):
    """The event has to stay out. The text says why, for a person."""


@dataclasses.dataclass
class ReadEvent:
    """An event of a file. Its Event has no id and no calendar yet.

    reminders is None when the file says nothing about them. recurrence_id is
    only there for a changed occurrence. names has the properties of the file."""

    event: Event
    reminders: list | None
    extra: list
    notes: list
    recurrence_id: str | None = None
    names: frozenset = frozenset()


@dataclasses.dataclass(frozen=True)
class FileTime:
    """A time in a file: a clock time, and its zone unless it is a whole day.

    is_moment is True for a UTC time, which says nothing about a person's zone."""

    clock: datetime.datetime
    zone: str | None
    is_moment: bool = False


class EventReader:
    """Reads the events of one file."""

    def __init__(self, zones):
        self.zones = zones

    def read(self, block, series=None):
        """Reads the lines of an event. series is the Event that this is an
        occurrence of. Raises CannotRead."""
        notes = []
        own_block, alarm_blocks = split_alarms(_without_files(block, notes))
        if sum(len(line) for line in own_block) > MOST_CHARACTERS:
            raise CannotRead("It is too large.")
        lines = read_lines(own_block)
        found = first_by_name(lines)
        if "DTSTART" not in found:
            raise CannotRead("It has no start.")
        event = self._read_times(found, notes)
        event = dataclasses.replace(
            event, **_read_words(found, notes), **_read_choices(found), video_link=_find_video_link(lines))
        extra = [line.text for line in lines if not _is_shown(line, event)]
        if sum(len(text) for text in extra) > MOST_EXTRA_CHARACTERS:
            extra = []
            notes.append("Some details that this app doesn't show were too long to keep.")
        recurrence_id = None
        if series is None and "RECURRENCE-ID" in found:
            # The rest of the series is not in the file.
            extra.append(found["RECURRENCE-ID"].text)
        elif series is not None:
            recurrence_id = self._name_occurrence(found["RECURRENCE-ID"], series)
        if series is None:
            event = _read_kind(self._read_repeats(event, lines, extra, notes), found)
        reminders = read_reminders(found.get("X-KEVIN-REMINDERS"), alarm_blocks, event, notes, self.read_moment)
        return ReadEvent(event, reminders, extra, notes, recurrence_id, frozenset(found))

    def _read_time(self, value, zone_name, notes):
        """Reads 20261225, 20261225T140000 or 20261225T130000Z."""
        match = FILE_TIME.fullmatch(value.strip())
        if match is None:
            raise CannotRead("Its time can't be read.")
        day, clock, is_utc = match.groups()
        try:
            moment = datetime.datetime.strptime(f"{day}{clock or '000000'}", "%Y%m%d%H%M%S").replace(second=0)
        except ValueError:
            raise CannotRead("Its time can't be read.") from None
        if not FIRST_YEAR <= moment.year <= LAST_YEAR:
            raise CannotRead(f"It is not between {FIRST_YEAR} and {LAST_YEAR}.")
        if clock is None:
            return FileTime(moment, None)
        if is_utc:
            return FileTime(moment, UTC, is_moment=True)
        if zone_name is None:
            return FileTime(moment, self.zones.default)
        zone = self.zones.find(zone_name)
        if zone is None:
            zone = self.zones.default
            notes.append(f"Its time zone is not known, so it is in {zone} now.")
        return FileTime(moment, zone)

    def _read_line(self, line, notes):
        """Reads the time of a DTSTART or a DTEND."""
        return self._read_time(line.value, line.params.get("TZID"), notes)

    def _in_zone(self, time, zone):
        """Returns the clock time in a zone, as a datetime."""
        if time.zone is None or time.zone == zone:
            return time.clock
        return _convert(time.clock, time.zone, zone)

    def _read_times(self, found, notes):
        """Returns an Event with its times and zones."""
        start = self._read_line(found["DTSTART"], notes)
        repeats = "RRULE" in found or "RDATE" in found
        if start.is_moment and not repeats:
            # Google writes single events like this. The calendar's zone is the
            # one the person had in front of them.
            start = FileTime(self._in_zone(start, self.zones.default), self.zones.default)
        all_day = start.zone is None
        end = self._read_end(found, start, notes)
        end_zone = None
        if not all_day and end.zone != start.zone:
            end_zone = end.zone
        if all_day and end.clock <= start.clock:
            end = FileTime(start.clock + ONE_DAY, None)
        elif not all_day and self._in_zone(end, start.zone) < start.clock:
            end = start
            end_zone = None
            notes.append("It ended before it started, so it ends when it starts now.")
        return Event(
            id="", calendar_id="", all_day=all_day,
            start=write_time(start.clock, all_day), end=write_time(end.clock, all_day),
            time_zone=start.zone, end_time_zone=end_zone)

    def _read_end(self, found, start, notes):
        """Returns the end of an event as a FileTime."""
        if "DTEND" in found:
            end = self._read_line(found["DTEND"], notes)
            if start.zone is None:
                return FileTime(datetime.datetime.combine(end.clock, datetime.time()), None)
            if end.zone is None:
                return FileTime(end.clock, start.zone)
            if end.is_moment:
                return FileTime(self._in_zone(end, start.zone), start.zone)
            return end
        if "DURATION" in found:
            length = read_duration(found["DURATION"].value)
            if length is not None:
                return FileTime(start.clock + length, start.zone)
        return start

    def _name_occurrence(self, line, series):
        """Returns how the store names the occurrence in a RECURRENCE-ID."""
        time = self._read_time(line.value, line.params.get("TZID") or series.time_zone, [])
        return self._write_occurrence(time, series)

    def _write_occurrence(self, time, series):
        """Writes a time of a file like the start of a series."""
        if series.all_day:
            return write_time(time.clock, all_day=True)
        if time.zone is None:
            # Only a day, for a series that has a clock time.
            first = read_time(series.start)
            return write_time(datetime.datetime.combine(time.clock, first.time()), all_day=False)
        return write_time(self._in_zone(time, series.time_zone), all_day=False)

    def _read_repeats(self, event, lines, extra, notes):
        """Returns the event with its rule, and its deleted and extra occurrences."""
        rules = [line for line in lines if line.name == "RRULE"]
        exdates = self._list_occurrences("EXDATE", lines, event)
        rdates = self._list_occurrences("RDATE", lines, event)
        if not rules and not rdates:
            return event
        rule = RULE_FOR_ONCE
        repeating_event = event
        try:
            if len(rules) > 1:
                raise UnusualRule()
            if rules:
                rule = read_file_rule(rules[0].value, event, lambda until: self.read_moment(until, event))
            repeating_event = dataclasses.replace(event, rrule=rule, exdates=exdates, rdates=rdates)
            require_quick(repeating_event)
        except UnusualRule:
            extra += [line.text for line in lines if line.name in ("RRULE", "RDATE", "EXDATE")]
            notes.append("Its repeat rule is too unusual, so only the first one is there.")
            return event
        if is_cut_off(repeating_event):
            notes.append(f"It happens very often, so only the first {MOST_WITHIN_DAYS} times are there.")
        return repeating_event

    def read_moment(self, value, event):
        """Returns the clock time in an event's zone for the UNTIL of its rule or
        for an alarm. A day means its last minute."""
        time = self._read_time(value, event.time_zone, [])
        if time.zone is None:
            return datetime.datetime.combine(time.clock, datetime.time(23, 59))
        return self._in_zone(time, event.time_zone or self.zones.default)

    def _list_occurrences(self, name, lines, event):
        """Returns the occurrences in the EXDATE or RDATE lines, in order."""
        occurrences = set()
        for line in lines:
            if line.name != name:
                continue
            for value in line.value.split(","):
                # A period has its end behind the slash.
                start = value.partition("/")[0]
                time = self._read_time(start, line.params.get("TZID") or event.time_zone, [])
                occurrences.add(self._write_occurrence(time, event))
        return tuple(sorted(occurrences))


def _without_files(block, notes):
    """Returns the lines without the files that are inside the event itself."""
    kept_lines = []
    for line in block:
        name_and_params = line.partition(":")[0].upper()
        if name_and_params.startswith("ATTACH") and "BINARY" in name_and_params:
            notes.append("A file that was attached to it was left out.")
        else:
            kept_lines.append(line)
    return kept_lines


def _convert(clock, old_zone, new_zone):
    """Moves a clock time to another zone."""
    moment = clock.replace(tzinfo=zoneinfo.ZoneInfo(old_zone))
    return utc_to_clock(moment, new_zone)


def _read_words(found, notes):
    """Returns the title, the place and the description."""
    description = to_marked_text(_text_of(found, "DESCRIPTION"))
    attachment = _text_of(found, "ATTACH")
    if attachment.startswith("https://") and attachment not in description:
        description = f"{description}\n\nAttachment: {attachment}".strip()
    return {
        "title": _shorten(" ".join(_text_of(found, "SUMMARY").split()), LONGEST_TITLE, "title", notes),
        "location": _shorten(_text_of(found, "LOCATION").strip(), LONGEST_LOCATION, "place", notes),
        "description": _shorten(description, LONGEST_DESCRIPTION, "description", notes),
    }


def _find_video_link(lines):
    """Returns the first link of a video call, or an empty text."""
    for line in lines:
        link = read_text(line.value).strip()
        if line.name in VIDEO_PROPERTIES and is_video_link(link):
            return link
    return ""


def _is_shown(line, event):
    """Returns whether the app shows what is in a line. An event can also have
    a phone number in a CONFERENCE, which it doesn't."""
    if line.name in VIDEO_PROPERTIES:
        return event.video_link != "" and read_text(line.value).strip() == event.video_link
    return line.name in KNOWN_PROPERTIES


def _text_of(found, name):
    """Returns the text of a property, or an empty one."""
    return read_text(found[name].value) if name in found else ""


def _shorten(text, longest, what, notes):
    """Cuts a text that is longer than a person could type."""
    if len(text) <= longest:
        return text
    notes.append(f"Its {what} was too long and is cut off.")
    return text[:longest]


def _read_choices(found):
    """Returns the fields that a person picks from a list."""
    colour = read_own_colour(found)
    if colour is None and "COLOR" in found:
        colour = read_colour(found["COLOR"].value)
    return {
        "colour": colour,
        "busy": _word_of(found, "TRANSP") != "TRANSPARENT",
        "status": STATUSES.get(_word_of(found, "STATUS"), "confirmed"),
        "visibility": VISIBILITIES.get(_word_of(found, "CLASS"), "default"),
    }


def _read_kind(event, found):
    """Returns the event as a birthday, if the file says so and it can be one."""
    if _word_of(found, KIND_PROPERTY) != BIRTHDAY.upper():
        return event
    year = _word_of(found, "X-KEVIN-BIRTH-YEAR")
    has_year = re.fullmatch("[0-9]{4}", year) is not None and int(year) >= FIRST_YEAR
    birthday = dataclasses.replace(event, kind=BIRTHDAY, birth_year=int(year) if has_year else None)
    return birthday if fits_birthday(birthday) else event


def _word_of(found, name):
    """Returns the value of a property in capitals, or an empty one."""
    return found[name].value.strip().upper() if name in found else ""
