"""The words that go to Kevin, made from the files in prompts/.

What people wrote goes in through one_line() only, see prompts/README.md.
"""

import datetime
import functools
import re
import string
import unicodedata
from pathlib import Path

from ..times import DAY_FORMAT, ONE_DAY

PROMPTS_FOLDER = Path(__file__).resolve().parent / "prompts"

DAYS_LISTED = 21
DAYS_IN_A_WEEK = 7
LONGEST_TITLE = 120
LONGEST_PLACE = 80
LONGEST_CALENDAR_NAME = 40
LONGEST_NOTE = 1000
LONGEST_LOG_LINE = 300
LONGEST_LOG = 12_000


@functools.cache
def _template(name):
    """Reads one of the prompt files."""
    return string.Template((PROMPTS_FOLDER / f"{name}.txt").read_text(encoding="utf-8").strip())


def fill(name, **values):
    """Returns a prompt with its values."""
    return _template(name).substitute(values)


def one_line(text, longest):
    """Returns what someone wrote as one short line that can't close a block."""
    characters = []
    for character in text:
        # Line breaks, and marks that nobody can see.
        is_hidden = unicodedata.category(character) in ("Cc", "Cf", "Zl", "Zp")
        characters.append(" " if is_hidden else character)
    line = re.sub(" +", " ", "".join(characters)).strip()
    line = line.replace("<", "‹").replace(">", "›")
    if len(line) > longest:
        return line[:longest].rstrip() + "…"
    return line


def write_day(day):
    """Returns a day like "Fri 2026-12-25"."""
    return day.strftime(f"%a {DAY_FORMAT}")


def write_now(now, time_zone):
    """Says what time it is. now is a clock time in the person's zone."""
    return f"Now it is {write_day(now)}, {now:%H:%M}, in the time zone {time_zone}."


def list_days(today):
    """Returns the next three weeks, because a model can't count days."""
    lines = []
    for number in range(DAYS_LISTED):
        line = write_day(today + number * ONE_DAY)
        if number == 0:
            line += " (today)"
        if number == 1:
            line += " (tomorrow)"
        lines.append(line)
    return "\n".join(lines)


def list_weekdays(today):
    """Returns the date that each weekday's name means: the next one after today.

    Without this list, the model takes today when the name is today's."""
    lines = []
    for number in range(1, DAYS_IN_A_WEEK + 1):
        day = today + number * ONE_DAY
        lines.append(f"{day:%A} = {day:{DAY_FORMAT}}")
    return "\n".join(lines)


def quick_add_prompt(sentence, now, time_zone):
    """Asks for the parts of an event in a sentence."""
    return fill(
        "quick-add",
        now=write_now(now, time_zone),
        days=list_days(now.date()),
        weekdays=list_weekdays(now.date()),
        sentence=one_line(sentence, len(sentence)))


def ask_prompt(question, now, time_zone, events, free_times, time_format):
    """Asks a question about events.

    events are CalendarLines and free_times are DayWithFreeTime, both from
    choose.py."""
    return fill(
        "ask",
        fence=fill("fence"),
        now=write_now(now, time_zone),
        events=_write_events(events) or "| (no events)",
        free=_write_free_times(free_times, now.date()),
        question=one_line(question, len(question)),
        time_example="2:30 pm" if time_format == "12h" else "14:30")


def crash_prompt(report, now):
    """Asks what went wrong, from the log in a debug report."""
    return fill(
        "crash",
        now=f"Now it is {now:%Y-%m-%d %H:%M} UTC.",
        app=one_line(f"{report['app_version']}, {report['platform']}", LONGEST_NOTE),
        reason="the app stopped" if report["reason"] == "crash" else "the person chose to",
        note=one_line(report["note"], LONGEST_NOTE) or "nothing",
        log=_write_log(report["lines"]))


def _write_log(lines):
    """Returns the newest lines that fit, because an error is near the end."""
    written = []
    room = LONGEST_LOG
    for line in reversed(lines):
        line = "| " + one_line(line, LONGEST_LOG_LINE)
        room -= len(line)
        if room < 0:
            break
        written.append(line)
    return "\n".join(reversed(written))


def _write_events(events):
    """Returns one numbered line for each event."""
    lines = []
    for number, event in enumerate(events, start=1):
        parts = [f"[{number}] {_write_times(event)}", one_line(event.title, LONGEST_TITLE) or "(no title)"]
        if event.location:
            parts.append("at " + one_line(event.location, LONGEST_PLACE))
        parts.append("in the calendar " + one_line(event.calendar_name, LONGEST_CALENDAR_NAME))
        lines.append("| " + ", ".join(parts))
    return "\n".join(lines)


def _write_times(event):
    """Says when an event is. Its end is the end of the last day for all_day."""
    if event.all_day:
        last_day = event.end - ONE_DAY
        if last_day == event.start:
            return f"{write_day(event.start)} the whole day"
        return f"{write_day(event.start)} to {write_day(last_day)} whole days"
    end = f"{event.end:%H:%M}"
    if event.end.date() != event.start.date():
        end = f"{write_day(event.end)} {end}"
    return f"{write_day(event.start)} {event.start:%H:%M} to {end}"


def _write_free_times(free_times, today):
    """Returns one line for each day, and says which one is today."""
    lines = []
    for day in free_times:
        slots = []
        for start, end in day.slots:
            slots.append(f"{start:%H:%M} to {end:%H:%M} ({_write_length(end - start)})")
        name = write_day(day.day)
        if day.day == today:
            name += " (today)"
        lines.append(f"{name}: {', '.join(slots) or 'not free'}")
    return "\n".join(lines)


def _write_length(length):
    """Returns a length like "2 h 30 min"."""
    hours, rest = divmod(length, datetime.timedelta(hours=1))
    minutes = rest // datetime.timedelta(minutes=1)
    words = []
    if hours:
        words.append(f"{hours} h")
    if minutes:
        words.append(f"{minutes} min")
    return " ".join(words)
