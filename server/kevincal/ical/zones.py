"""Finds the time zones that a file means. Outlook and others have their own names."""

import datetime

from icalendar.timezone.windows_to_olson import WINDOWS_TO_OLSON

from ..times import known_time_zones, offset_minutes
from .parts import first_by_name, read_lines

# Tried first, because many zones have the same offsets.
FAMILIAR_ZONES = (
    "America/New_York", "America/Chicago", "America/Denver", "America/Los_Angeles",
    "Europe/London", "Europe/Paris", "Europe/Athens", "Asia/Kolkata", "Asia/Tokyo", "Australia/Sydney",
)


class ZoneFinder:
    """Knows the zones of one file.

    default is the zone for a time that has none, like 9:00 anywhere."""

    def __init__(self, time_zone_blocks, default):
        self.default = default
        self._blocks = {}
        for block in time_zone_blocks:
            lines = read_lines(block)
            name = first_by_name(lines).get("TZID")
            if name is not None:
                self._blocks[name.value] = lines

    def find(self, name):
        """Returns the zone of the zone database for a TZID, or None."""
        found = find_by_name(name)
        if found is None and name in self._blocks:
            lines = self._blocks[name]
            place = first_by_name(lines).get("X-LIC-LOCATION")
            found = find_by_name(place.value) if place else None
            if found is None:
                found = _find_by_offsets(lines)
        return found


def find_by_name(name):
    """Returns the zone for a name like "Romance Standard Time", or for one like
    /example.org/20260101/Europe/Paris. None when there is no such zone."""
    parts = name.strip("/ ").split("/")
    for first in range(len(parts)):
        candidate = "/".join(parts[first:])
        if candidate in known_time_zones():
            return candidate
    return WINDOWS_TO_OLSON.get(name)


def _find_by_offsets(lines):
    """Returns a zone that is as far from UTC, in winter and in summer."""
    wanted_offsets = set()
    for line in lines:
        if line.name == "TZOFFSETTO":
            wanted_offsets.add(_read_offset(line.value))
    year = datetime.date.today().year
    for zone in (*FAMILIAR_ZONES, *WINDOWS_TO_OLSON.values()):
        if zone not in known_time_zones():
            continue
        offsets = set()
        for month in (1, 7):
            moment = datetime.datetime(year, month, 1, tzinfo=datetime.UTC)
            offsets.add(offset_minutes(moment, zone))
        if offsets == wanted_offsets:
            return zone
    return None


def _read_offset(text):
    """Returns the minutes of an offset like +0530, or None."""
    digits = text[1:5]
    if text[:1] not in ("+", "-") or len(digits) != 4 or not digits.isdecimal():
        return None
    minutes = int(digits[:2]) * 60 + int(digits[2:])
    return -minutes if text[0] == "-" else minutes
