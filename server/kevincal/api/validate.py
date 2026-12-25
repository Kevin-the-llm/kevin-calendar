"""Checks what the app sends. Every error message is safe to show."""

import functools
import zoneinfo

from .errors import bad_request


@functools.cache
def known_time_zones():
    """Returns every IANA zone name this server knows."""
    return frozenset(zoneinfo.available_timezones())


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


SETTINGS_CHECKS = {
    "time_zone": time_zone,
    "secondary_time_zone": optional_time_zone,
    "week_start": one_of(("monday", "saturday", "sunday")),
    "time_format": one_of(("12h", "24h")),
    "default_view": one_of(("automatic", "day", "week", "month", "year", "schedule", "custom")),
    "custom_view_days": one_of((2, 3, 4, 5, 6, 7, 14, 21, 28)),
    "event_length_minutes": number_between(5, 24 * 60),
    "show_weekends": switch,
    "show_week_numbers": switch,
    "show_declined_events": switch,
    "dim_past_events": switch,
    "theme": one_of(("system", "light", "dark")),
}


def settings_change(body):
    """Returns the settings to change. Unknown fields are ignored."""
    body = json_object(body)
    changes = {}
    for name, check in SETTINGS_CHECKS.items():
        if name in body:
            changes[name] = check(name, body[name])
    return changes
