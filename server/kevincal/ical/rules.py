"""Turns the repeat rules of files into those of the store, and back.

A file ends a rule at a moment, the store at the end of a day."""

import datetime
import re
import time

from ..repeats import (
    RULE_DAY_FORMAT,
    has_more,
    list_by_rule,
    read_rule,
    read_time,
    write_rule,
)
from ..times import DAY_FORMAT, clock_to_utc

DAYS_CHECKED = 3 * 366

# Some rules never happen, like every February 30. Looking for the next time
# then takes long, and would do so at every change.
MOST_SECONDS = 1.0

WHOLE_NUMBERS = "-?[0-9]{1,3}(,-?[0-9]{1,3})*"
WEEKDAY = "(MO|TU|WE|TH|FR|SA|SU)"

RULE_PARTS = {
    "FREQ": "MINUTELY|HOURLY|DAILY|WEEKLY|MONTHLY|YEARLY",
    "INTERVAL": "[1-9][0-9]{0,4}",
    "COUNT": "[1-9][0-9]{0,4}",
    "UNTIL": "[0-9]{8}",
    "WKST": WEEKDAY,
    "BYDAY": f"[+-]?[0-9]{{0,2}}{WEEKDAY}(,[+-]?[0-9]{{0,2}}{WEEKDAY})*",
    "BYMONTHDAY": WHOLE_NUMBERS,
    "BYMONTH": WHOLE_NUMBERS,
    "BYYEARDAY": WHOLE_NUMBERS,
    "BYWEEKNO": WHOLE_NUMBERS,
    "BYSETPOS": WHOLE_NUMBERS,
    "BYHOUR": WHOLE_NUMBERS,
    "BYMINUTE": WHOLE_NUMBERS,
}

# With any other part, a rule by the hour or minute can search for ever.
SIMPLE_PARTS = {"FREQ", "INTERVAL", "COUNT", "UNTIL", "WKST"}


class UnusualRule(ValueError):
    """The store can't hold this rule."""


def read_file_rule(value, event, until_in_zone):
    """Returns the store's rule for the RRULE of a file.

    until_in_zone turns the text of an UNTIL into a clock time in the event's
    zone. Raises UnusualRule when the rule can't be held."""
    try:
        parts = read_rule(value.strip().upper())
        if "UNTIL" in parts:
            parts["UNTIL"] = _last_day(until_in_zone(parts["UNTIL"]), event)
    except ValueError:
        raise UnusualRule() from None
    # Seconds are not kept, so this one says nothing.
    if parts.get("BYSECOND") == "0":
        del parts["BYSECOND"]
    for name, text in parts.items():
        if name not in RULE_PARTS or not re.fullmatch(RULE_PARTS[name], text):
            raise UnusualRule()
    if "FREQ" not in parts or ("COUNT" in parts and "UNTIL" in parts):
        raise UnusualRule()
    if parts["FREQ"] in ("MINUTELY", "HOURLY") and not SIMPLE_PARTS.issuperset(parts):
        raise UnusualRule()
    if event.all_day and (parts["FREQ"] in ("MINUTELY", "HOURLY") or "BYHOUR" in parts or "BYMINUTE" in parts):
        raise UnusualRule()
    return write_rule(parts)


def require_quick(event):
    """Raises UnusualRule when it takes long to work out when an event happens."""
    started_at = time.monotonic()
    last_day = datetime.date.today() + datetime.timedelta(days=DAYS_CHECKED)
    try:
        list_by_rule(event, last_day)
        has_more(event, last_day)
    except (ValueError, OverflowError):
        raise UnusualRule() from None
    if time.monotonic() - started_at > MOST_SECONDS:
        raise UnusualRule()


def _last_day(until, event):
    """Returns the last day that has an occurrence, for a rule that ends at a
    clock time."""
    is_before_the_event = not event.all_day and until.time() < read_time(event.start).time()
    if is_before_the_event:
        until -= datetime.timedelta(days=1)
    return until.strftime(RULE_DAY_FORMAT)


def write_file_rule(event):
    """Returns the RRULE for a file."""
    parts = read_rule(event.rrule)
    if "UNTIL" in parts and not event.all_day:
        last_day = datetime.datetime.strptime(parts["UNTIL"], RULE_DAY_FORMAT).strftime(DAY_FORMAT)
        # A file wants a UTC time here.
        end_of_day = clock_to_utc(f"{last_day}T23:59", event.time_zone)
        parts["UNTIL"] = end_of_day.replace("-", "").replace(":", "")
    return write_rule(parts)
