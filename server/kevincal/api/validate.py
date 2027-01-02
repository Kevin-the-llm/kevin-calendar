"""Checks what the app sends. Every error message is safe to show."""

import dataclasses
import datetime
import re
import uuid

from ..birthdays import BIRTHDAY, KINDS, fits_birthday
from ..ical.guests import is_address
from ..models import Event, Guest
from ..repeats import (
    RULE_DAY_FORMAT,
    has_ended_before,
    is_same_but_for_end,
    read_rule,
    write_rule,
)
from ..store.guests import ANSWERS
from ..store.series import SCOPES
from ..times import CLOCK_FORMAT, DAY_FORMAT, known_time_zones, when_it_happens
from ..video import is_video_link
from .errors import bad_request


def json_object(body):
    """The body must be a JSON object."""
    if not isinstance(body, dict):
        raise bad_request("the body must be a JSON object")
    return body


def one_of(allowed_values):
    """Makes a check for a field with a fixed list of values of one type."""
    expected_type = type(allowed_values[0])

    def check(name, value):
        # In Python 3.0 == 3 and True == 1, so the type must match too.
        if type(value) is not expected_type or value not in allowed_values:
            raise bad_request(f"{name} must be one of {', '.join(map(str, allowed_values))}")
        return value
    return check


def number_between(smallest, largest):
    """Makes a check for a whole number in a range."""
    def check(name, value):
        if isinstance(value, bool) or not isinstance(value, int) or not smallest <= value <= largest:
            raise bad_request(f"{name} must be a whole number from {smallest} to {largest}")
        return value
    return check


def switch(name, value):
    """The field must be true or false."""
    if not isinstance(value, bool):
        raise bad_request(f"{name} must be true or false")
    return value


def time_zone(name, value):
    """The field must be a zone name this server knows."""
    if not isinstance(value, str) or value not in known_time_zones():
        raise bad_request(f"{name} is not a known time zone")
    return value


def optional_time_zone(name, value):
    """The field must be a zone name or null."""
    if value is None:
        return None
    return time_zone(name, value)


MOST_WORLD_CLOCK_ZONES = 10


def time_zones(name, value):
    """The field must be a short list of different zone names."""
    if not isinstance(value, list) or len(value) > MOST_WORLD_CLOCK_ZONES:
        raise bad_request(f"{name} must be a list of at most {MOST_WORLD_CLOCK_ZONES} time zones")
    for zone in value:
        time_zone(name, zone)
    if len(set(value)) < len(value):
        raise bad_request(f"{name} has the same time zone twice")
    return value


SETTINGS_CHECKS = {
    "time_zone": time_zone,
    "secondary_time_zone": optional_time_zone,
    "third_time_zone": optional_time_zone,
    "world_clock": time_zones,
    "week_start": one_of(("monday", "saturday", "sunday")),
    "time_format": one_of(("12h", "24h")),
    "default_view": one_of(("automatic", "day", "week", "month", "year", "schedule", "custom")),
    "custom_view_days": one_of((2, 3, 4, 5, 6, 7, 14, 21, 28)),
    "event_length_minutes": number_between(5, 24 * 60),
    "show_weekends": switch,
    "show_week_numbers": switch,
    "show_declined_events": switch,
    "dim_past_events": switch,
    "kevin": switch,
    "show_tasks": switch,
    "declined_family": switch,
    "theme": one_of(("system", "light", "dark")),
}


def settings_change(body):
    """Returns the settings to change. Unknown fields are ignored."""
    return checked_fields(body, SETTINGS_CHECKS)


COLOURS = ("indigo", "teal", "plum", "olive", "brown", "red",
           "rust", "green", "blue", "violet", "rose", "grey")
OWN_COLOUR = re.compile("#[0-9A-F]{6}")
# Moments sort as text only while every year has four digits.
LONGEST_KEY = 100
LONGEST_TASK_TITLE = 1024
TASK_TIME_FORMAT = "%H:%M"
LONGEST_SEARCH = 200
LONGEST_FOR_KEVIN = 500
MOST_LOG_LINES = 1000
LONGEST_LOG_LINE = 500

FIRST_YEAR = 1900
LAST_YEAR = 2200


def text_up_to(longest):
    """Makes a check for text that may be empty."""
    def check(name, value):
        if not isinstance(value, str) or len(value) > longest:
            raise bad_request(f"{name} must be text of at most {longest} characters")
        return value
    return check


def filled_text_up_to(longest):
    """Makes a check for text that says something."""
    check_text = text_up_to(longest)

    def check(name, value):
        if not check_text(name, value).strip():
            raise bad_request(f"{name} must not be empty")
        return value.strip()
    return check


def colour(name, value):
    """The field must be one of the app's colours, or one of the person's own."""
    is_own = isinstance(value, str) and OWN_COLOUR.fullmatch(value)
    if not is_own and value not in COLOURS:
        raise bad_request(f"{name} must be like #3D4C9E or one of {', '.join(COLOURS)}")
    return value


def optional_colour(name, value):
    """The field must be a colour, or null for the calendar's own."""
    if value is None:
        return None
    return colour(name, value)


def optional_birth_year(name, value):
    """The field must be a year, or null when nobody knows it."""
    if value is None:
        return None
    return number_between(FIRST_YEAR, LAST_YEAR)(name, value)


def day(name, value):
    """The field must be a day like 2026-12-25."""
    return _written_as(DAY_FORMAT, "a day like 2026-12-25", name, value)


def clock_time(name, value):
    """The field must be a clock time like 2026-12-25T14:00."""
    return _written_as(CLOCK_FORMAT, "a time like 2026-12-25T14:00", name, value)


def _written_as(time_format, description, name, value):
    """The field must be a time in exactly this format."""
    try:
        parsed = datetime.datetime.strptime(value, time_format)
    except (TypeError, ValueError):
        raise bad_request(f"{name} must be {description}") from None
    # strptime() also takes 2026-1-5, which would sort wrongly.
    if parsed.strftime(time_format) != value:
        raise bad_request(f"{name} must be {description}")
    if not FIRST_YEAR <= parsed.year <= LAST_YEAR:
        raise bad_request(f"{name} must be between {FIRST_YEAR} and {LAST_YEAR}")
    return value


def task_time(name, value):
    """The field must be a time of day like 18:00, or null for a task without one."""
    if value is None:
        return None
    problem = bad_request(f"{name} must be a time like 18:00")
    try:
        parsed = datetime.datetime.strptime(value, TASK_TIME_FORMAT)
    except (TypeError, ValueError):
        raise problem from None
    # strptime() also takes 9:5, which would sort wrongly.
    if parsed.strftime(TASK_TIME_FORMAT) != value:
        raise problem
    return value


def event_id(name, value):
    """The field must be a UUID in small letters, which the app makes."""
    try:
        is_uuid = str(uuid.UUID(value)) == value
    except (TypeError, ValueError, AttributeError):
        is_uuid = False
    if not is_uuid:
        raise bad_request(f"{name} must be a UUID")
    return value


CALENDAR_CHECKS = {
    "name": filled_text_up_to(200),
    "description": text_up_to(8000),
    "time_zone": time_zone,
}

SUBSCRIPTION_CHECKS = {"refresh_hours": number_between(1, 7 * 24)}

MOST_REMINDERS = 5
MINUTES_IN_A_DAY = 24 * 60

# An all-day event starts at midnight, so a reminder can come up to a day later.
check_reminder = number_between(-MINUTES_IN_A_DAY + 1, 28 * MINUTES_IN_A_DAY)


def reminders(name, value):
    """The field must be a short list of minutes before the start."""
    if not isinstance(value, list) or len(value) > MOST_REMINDERS:
        raise bad_request(f"{name} must be a list of at most {MOST_REMINDERS} reminders")
    for minutes in value:
        check_reminder(name, minutes)
    return sorted(set(value))


def optional_reminders(name, value):
    """The field must be reminders, or null for those of the calendar."""
    if value is None:
        return None
    return reminders(name, value)


MY_CALENDAR_CHECKS = {
    "colour": colour,
    "shown": switch,
    "position": number_between(0, 1000),
    "reminders": reminders,
    "reminders_all_day": reminders,
}

# start and end are checked together with all_day, in check_event_times().
RULE_PARTS = {
    "FREQ": re.compile("DAILY|WEEKLY|MONTHLY|YEARLY"),
    "INTERVAL": re.compile("[1-9][0-9]{0,2}"),
    "COUNT": re.compile("[1-9][0-9]{0,3}"),
    "UNTIL": re.compile("[0-9]{8}"),
    "WKST": re.compile("MO|SA|SU"),
    "BYDAY": re.compile("(-1|[1-5])?(MO|TU|WE|TH|FR|SA|SU)(,(MO|TU|WE|TH|FR|SA|SU))*"),
    "BYMONTHDAY": re.compile("-1|[1-9]|[12][0-9]|3[01]"),
}


def repeat_rule(name, value):
    """The field must be a rule that the app can make, or null.

    Each of these gives occurrences for ever. Other rules can give none, and
    looking for the next one would then take seconds."""
    if value is None:
        return None
    problem = bad_request(f"{name} is not a repeat rule that can be sent")
    try:
        parts = read_rule(text_up_to(500)(name, value))
    except ValueError:
        raise problem from None
    for part, text in parts.items():
        if part not in RULE_PARTS or not RULE_PARTS[part].fullmatch(text):
            raise problem
    frequency = parts.get("FREQ")
    weekdays = parts.get("BYDAY", "")
    has_number = weekdays[:1].isdigit() or weekdays.startswith("-")
    if frequency is None or ("COUNT" in parts and "UNTIL" in parts):
        raise problem
    if weekdays and frequency not in ("WEEKLY", "MONTHLY"):
        raise problem
    if weekdays and has_number != (frequency == "MONTHLY"):
        raise problem
    if has_number and ("," in weekdays or "BYMONTHDAY" in parts):
        raise problem
    if "BYMONTHDAY" in parts and frequency != "MONTHLY":
        raise problem
    if "UNTIL" in parts:
        _written_as(RULE_DAY_FORMAT, "a rule with an UNTIL like 20270131", name, parts["UNTIL"])
    return value


def optional_video_link(name, value):
    """Checks the link of a video call, or an empty text for none."""
    if value == "":
        return value
    if not isinstance(value, str) or not is_video_link(value):
        raise bad_request(f"{name} must be an https:// address")
    return value


MOST_ATTACHMENTS = 20

ATTACHMENT_CHECKS = {
    "id": filled_text_up_to(100),
    "name": filled_text_up_to(200),
    "size": number_between(0, 10 * 1024 * 1024),
}


def attachments(name, value):
    """The field must be a short list of files that were uploaded before."""
    if not isinstance(value, list) or len(value) > MOST_ATTACHMENTS:
        raise bad_request(f"{name} must be a list of at most {MOST_ATTACHMENTS} files")
    return tuple(
        checked_fields(attachment, ATTACHMENT_CHECKS, required=tuple(ATTACHMENT_CHECKS))
        for attachment in value)


EVENT_CHECKS = {
    "calendar_id": filled_text_up_to(100),
    "title": text_up_to(1000),
    "description": text_up_to(20000),
    "location": text_up_to(1000),
    "video_link": optional_video_link,
    "all_day": switch,
    "start": text_up_to(16),
    "end": text_up_to(16),
    "time_zone": optional_time_zone,
    "end_time_zone": optional_time_zone,
    "colour": optional_colour,
    "attachments": attachments,
    "busy": switch,
    "visibility": one_of(("default", "public", "private")),
    "rrule": repeat_rule,
    "birth_year": optional_birth_year,
}


MOST_GUESTS = 200
LONGEST_NOTE = 500
LONGEST_MESSAGE = 1024 * 1024


def address(name, value):
    """The field must be an email address. Its capitals don't count."""
    text = text_up_to(300)(name, value).strip().lower()
    if not is_address(text):
        raise bad_request(f"{name} is not an email address")
    return text


GUEST_CHECKS = {"address": address, "name": text_up_to(200), "is_optional": switch}


def guests(name, value):
    """The field must be a list of people, each of them once."""
    if not isinstance(value, list) or len(value) > MOST_GUESTS:
        raise bad_request(f"{name} must be a list of at most {MOST_GUESTS} people")
    guests_by_address = {}
    for guest in value:
        fields = checked_fields(guest, GUEST_CHECKS, required=("address",))
        guests_by_address[fields["address"]] = Guest(**fields)
    return list(guests_by_address.values())


def guest_change(body):
    """Returns the Guests that an event should have, or None to leave them."""
    return checked_fields(body, {"guests": guests}).get("guests")


def invitation_answer(body):
    """Returns (answer, note)."""
    checks = {"answer": one_of(ANSWERS), "note": text_up_to(LONGEST_NOTE)}
    fields = checked_fields(body, checks, required=("answer",))
    return fields["answer"], fields.get("note", "").strip()


def busy_times_request(body, longest_in_days):
    """Returns (addresses, (first day, day after the last), event id or None)."""
    checks = {"addresses": addresses, "from": day, "to": day, "without_event_id": text_up_to(100)}
    fields = checked_fields(body, checks, required=("addresses", "from", "to"))
    first_day = datetime.date.fromisoformat(fields["from"])
    day_after = datetime.date.fromisoformat(fields["to"])
    if not 0 < (day_after - first_day).days <= longest_in_days:
        raise bad_request(f"ask for 1 to {longest_in_days} days")
    return fields["addresses"], (fields["from"], fields["to"]), fields.get("without_event_id")


def addresses(name, value):
    """The field must be a list of email addresses."""
    if not isinstance(value, list) or len(value) > MOST_GUESTS:
        raise bad_request(f"{name} must be a list of at most {MOST_GUESTS} addresses")
    return [address(name, entry) for entry in value]


def mail_message(body):
    """Returns the fields of a message that Kevin Email found in a mail."""
    checks = {
        "ics": filled_text_up_to(LONGEST_MESSAGE),
        "sender": text_up_to(300),
        "my_address": address,
        "is_verified": switch,
        "is_known_sender": switch,
    }
    return checked_fields(body, checks, required=checks)


# What a person changes on an event for themselves only.
MY_EVENT_CHECKS = {"reminders": optional_reminders}


def checked_fields(body, checks, required=()):
    """Returns the fields of the body that have a check. Others are ignored."""
    body = json_object(body)
    for name in required:
        if name not in body:
            raise bad_request(f"{name} is missing")
    fields = {}
    for name, check in checks.items():
        if name in body:
            fields[name] = check(name, body[name])
    return fields


def new_event(body):
    """Returns the Event to make."""
    checks = {"id": event_id, "kind": one_of(KINDS), **EVENT_CHECKS}
    required = ("id", "calendar_id", "all_day", "start", "end")
    return check_kind(check_event_times(Event(**checked_fields(body, checks, required))))


def event_change(body):
    """Returns (base revision, a function that changes an Event)."""
    base_revision = json_object(body).get("base_revision")
    if type(base_revision) is not int:
        raise bad_request("base_revision must be a whole number")

    def make_changed(event):
        checks = EVENT_CHECKS
        if _is_own_rule(event, body.get("rrule")):
            checks = {**EVENT_CHECKS, "rrule": _own_rule}
        changes = checked_fields(body, checks)
        return check_kind(check_event_times(dataclasses.replace(event, **changes)))
    return base_revision, make_changed


def _is_own_rule(event, rule):
    """Returns whether a rule is the event's own, but for when it ends.

    An imported rule can be one that the app can't make. Undoing a change to it
    sends it back."""
    if event.rrule is None or not isinstance(rule, str):
        return False
    try:
        return is_same_but_for_end(rule, event.rrule)
    except ValueError:
        return False


def _own_rule(name, rule):
    """The end of the rule must be one that the app can make."""
    parts = read_rule(rule)
    end = {part: text for part, text in parts.items() if part in ("COUNT", "UNTIL")}
    repeat_rule(name, write_rule({"FREQ": "DAILY", **end}))
    return rule


def attached_file_ids(body):
    """Returns the ids of the files that an event in a body has."""
    found_attachments = attachments("attachments", json_object(body).get("attachments", []))
    return [attachment["id"] for attachment in found_attachments]


def my_event_change(body):
    """Returns the fields of an event that the person changes for themselves."""
    return checked_fields(body, MY_EVENT_CHECKS)


def check_event_times(event):
    """Returns the event if its times and zones fit together."""
    check_time = day if event.all_day else clock_time
    check_time("start", event.start)
    check_time("end", event.end)
    if event.rrule is not None and has_ended_before(event.rrule, event.start):
        raise bad_request("the last repeat is before the event starts")
    if event.all_day:
        if event.end <= event.start:
            raise bad_request("an all-day event must end on a later day than it starts")
        # A day is the same day everywhere.
        return dataclasses.replace(event, time_zone=None, end_time_zone=None)
    if event.time_zone is None:
        raise bad_request("time_zone is missing")
    starts, ends = when_it_happens(event)
    if ends < starts:
        raise bad_request("the event ends before it starts")
    return event


def check_kind(event):
    """Returns the event if it can be what its kind says."""
    if event.kind == BIRTHDAY and not fits_birthday(event):
        raise bad_request("a birthday is one whole day, every year from the birth or later")
    if event.kind != BIRTHDAY and event.birth_year is not None:
        raise bad_request("only a birthday has a birth_year")
    return event


def new_task(body):
    """Returns the fields of a task to make on a day."""
    checks = {"title": filled_text_up_to(LONGEST_TASK_TITLE), "date": day, "time": task_time}
    return checked_fields(body, checks, required=checks)


def task_move(body):
    """Returns the day and the time that a task moves to."""
    checks = {"date": day, "time": task_time}
    return checked_fields(body, checks, required=checks)


def shown_date(body):
    """Returns the day on which the app showed a task."""
    checks = {"date": day}
    return checked_fields(body, checks, required=checks)["date"]


def day_range(query, longest_in_days):
    """Returns the days "from" and "to" of a query as dates."""
    first_day = datetime.date.fromisoformat(day("from", _one_value(query, "from")))
    day_after = datetime.date.fromisoformat(day("to", _one_value(query, "to")))
    if first_day >= day_after:
        raise bad_request("to must be later than from")
    if (day_after - first_day).days > longest_in_days:
        raise bad_request(f"ask for at most {longest_in_days} days at once")
    return first_day, day_after


def one_day(query):
    """Returns the "day" of a query as a date."""
    return datetime.date.fromisoformat(day("day", _one_value(query, "day")))


def search_query(query):
    """Returns (words, (first day, day after the last), calendar id).

    All but the words can be None."""
    words = text_up_to(LONGEST_SEARCH)("q", _one_value(query, "q"))
    first_day = day("from", _one_value(query, "from")) if "from" in query else None
    day_after = day("to", _one_value(query, "to")) if "to" in query else None
    calendar_id = _one_value(query, "calendar") if "calendar" in query else None
    return words, (first_day, day_after), calendar_id


def words_for_kevin(body, name):
    """Returns (what the person wrote to Kevin, their zone)."""
    checks = {name: filled_text_up_to(LONGEST_FOR_KEVIN), "zone": time_zone}
    fields = checked_fields(body, checks, required=checks)
    return fields[name], fields["zone"]


def memory_switch(body):
    """Returns whether Kevin's memory should be on."""
    checks = {"on": switch}
    return checked_fields(body, checks, required=checks)["on"]


def new_debug_report(body):
    """Returns a log that the app sends, with what it says about it."""
    checks = {
        "reason": one_of(("manual", "crash")),
        "app_version": text_up_to(40),
        "platform": text_up_to(200),
        "note": text_up_to(1000),
        "lines": log_lines,
    }
    return checked_fields(body, checks, required=checks)


def log_lines(name, value):
    """The field must be the lines of a log."""
    if not isinstance(value, list) or not 1 <= len(value) <= MOST_LOG_LINES:
        raise bad_request(f"{name} must be a list of 1 to {MOST_LOG_LINES} lines")
    check_line = text_up_to(LONGEST_LOG_LINE)
    return [check_line("a line", line) for line in value]


def occurrence_query(query):
    """Returns (scope, at) of a call about a repeating event. at can be None."""
    scope = one_of(SCOPES)("scope", _one_value(query, "scope")) if "scope" in query else "all"
    recurrence_id = _one_value(query, "at") if "at" in query else None
    if recurrence_id is None and scope != "all":
        raise bad_request("at is missing")
    return scope, recurrence_id


def optional_cursor(query):
    """Returns the cursor of a query as a number, or None without one."""
    if "cursor" not in query:
        return None
    cursor = _one_value(query, "cursor")
    if not is_seq(cursor):
        raise bad_request("cursor is not valid")
    return int(cursor)


def last_event_id(header):
    """Returns where a live connection goes on, or None for a new one."""
    return int(header) if header and is_seq(header) else None


def is_seq(text):
    """Returns whether text is a number that fits in the change log."""
    return text.isascii() and text.isdecimal() and len(text) <= 18


def idempotency_key(header):
    """Returns the key of a write, or None without one."""
    if header is None:
        return None
    if not 1 <= len(header) <= LONGEST_KEY:
        raise bad_request(f"Idempotency-Key must have 1 to {LONGEST_KEY} characters")
    return header


def query_value(query, name, check):
    """Returns one checked value of a query."""
    return check(name, _one_value(query, name))


def _one_value(query, name):
    """Returns the only value a query gives for a name."""
    values = query.get(name, [])
    if len(values) != 1:
        raise bad_request(f"send {name} once")
    return values[0]
