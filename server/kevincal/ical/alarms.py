"""Reads and writes the alarms of an event, which are the reminders of the app."""

import datetime
import re

from ..repeats import read_time
from .parts import first_by_name, read_lines

DURATION = re.compile(
    r"([+-]?)P(?:(\d{1,4})W)?(?:(\d{1,5})D)?(?:T(?:(\d{1,5})H)?(?:(\d{1,6})M)?(?:(\d{1,7})S)?)?")

MOST_REMINDERS = 5
LONGEST_BEFORE = 28 * 24 * 60
LONGEST_AFTER = 24 * 60 - 1

# Says in our own files whether the alarms are the event's own or the calendar's.
MARK = "X-KEVIN-REMINDERS"
MARK_OWN = "OWN"
MARK_CALENDAR = "CALENDAR"


def read_duration(text):
    """Reads a length like PT1H30M or -P1D. Returns None for other text."""
    match = DURATION.fullmatch(text.strip().upper())
    if match is None:
        return None
    sign, *numbers = match.groups()
    weeks, days, hours, minutes, seconds = [int(number or 0) for number in numbers]
    length = datetime.timedelta(weeks=weeks, days=days, hours=hours, minutes=minutes, seconds=seconds)
    return -length if sign == "-" else length


def read_reminders(mark, alarm_blocks, event, notes, read_moment):
    """Returns the minutes before the start, or None for those of the calendar.

    mark is the Line of MARK, or None. read_moment reads a time of the file."""
    if mark is not None and mark.value == MARK_CALENDAR:
        return None
    if mark is None and not alarm_blocks:
        return None
    reminders = set()
    for block in alarm_blocks:
        trigger = first_by_name(read_lines(block)).get("TRIGGER")
        minutes = _read_trigger(trigger, event, read_moment) if trigger else None
        if minutes is not None:
            reminders.add(minutes)
    kept_reminders = [minutes for minutes in sorted(reminders) if -LONGEST_AFTER <= minutes <= LONGEST_BEFORE]
    kept_reminders = kept_reminders[:MOST_REMINDERS]
    if len(kept_reminders) < len(reminders):
        notes.append("Some of its reminders were left out.")
    return kept_reminders


def _read_trigger(trigger, event, read_moment):
    """Returns how many minutes before the start an alarm rings, or None."""
    start = read_time(event.start)
    if trigger.params.get("VALUE") == "DATE-TIME":
        try:
            rings_at = read_moment(trigger.value, event)
        except ValueError:
            return None
    else:
        after = read_duration(trigger.value)
        if after is None:
            return None
        rings_at = start + after
        if trigger.params.get("RELATED", "").upper() == "END":
            rings_at = read_time(event.end) + after
    return round((start - rings_at).total_seconds() / 60)


def write_alarms(reminders, is_own, title):
    """Returns the lines for an event's reminders. is_own is None to not say
    whose they are."""
    lines = []
    if is_own is not None:
        lines.append(f"{MARK}:{MARK_OWN if is_own else MARK_CALENDAR}")
    for minutes in reminders:
        sign = "-" if minutes >= 0 else ""
        lines += [
            "BEGIN:VALARM", "ACTION:DISPLAY", f"DESCRIPTION:{title or 'Reminder'}",
            f"TRIGGER:{sign}PT{abs(minutes)}M", "END:VALARM"]
    return lines
