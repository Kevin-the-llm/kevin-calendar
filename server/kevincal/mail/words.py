"""What a reminder says in an email."""

import datetime

from ..times import DAY_FORMAT, ONE_DAY, UTC_FORMAT, utc_to_clock

LONGEST_TITLE_IN_SUBJECT = 150

WHY_IT_CAME = (
    "You asked for this email in Kevin Calendar. To stop it, change the email\n"
    "reminders of the event or of its calendar.")


def write_mail(reminder, settings):
    """Returns (subject, text) for an EmailReminder."""
    instance = reminder.instance
    title = _on_one_line(instance["title"]) or "(No title)"
    when = _write_when(instance, settings)
    lines = [title, "", "When: " + when]
    if instance["location"]:
        lines.append("Where: " + _on_one_line(instance["location"]))
    lines += ["Calendar: " + _on_one_line(reminder.calendar_name), "", WHY_IT_CAME]
    return f"Reminder: {title[:LONGEST_TITLE_IN_SUBJECT]}, {when}", "\n".join(lines) + "\n"


def _on_one_line(words):
    """Returns words without line breaks, which a subject can't have."""
    return " ".join(words.split())


def _write_when(instance, settings):
    """Returns the time of an instance on the person's own clock."""
    if instance["all_day"]:
        first_day = datetime.datetime.strptime(instance["start"], DAY_FORMAT)
        last_day = datetime.datetime.strptime(instance["end"], DAY_FORMAT) - ONE_DAY
        if last_day <= first_day:
            return _write_day(first_day)
        return f"{_write_day(first_day)} to {_write_day(last_day)}"
    start = _clock_time(instance["start"], settings.time_zone)
    end = _clock_time(instance["end"], settings.time_zone)
    words = f"{_write_day(start)}, {_write_time(start, settings)}"
    if end == start:
        return words
    if end.date() == start.date():
        return f"{words} to {_write_time(end, settings)}"
    return f"{words} to {_write_day(end)}, {_write_time(end, settings)}"


def _clock_time(moment, time_zone):
    """Turns a moment like 2026-12-25T13:00:00Z into what the clock shows."""
    utc_moment = datetime.datetime.strptime(moment, UTC_FORMAT).replace(tzinfo=datetime.UTC)
    return utc_to_clock(utc_moment, time_zone)


def _write_day(day):
    """Writes a day like "Friday 25 December 2026"."""
    return f"{day:%A} {day.day} {day:%B %Y}"


def _write_time(clock_time, settings):
    """Writes a time like "2:00 pm", or "14:00" for who likes that better."""
    if settings.time_format == "24h":
        return f"{clock_time:%H:%M}"
    hour = clock_time.hour % 12 or 12
    half = "am" if clock_time.hour < 12 else "pm"
    return f"{hour}:{clock_time:%M} {half}"
