"""Clock times, days and time zones.

An event keeps the clock time a person typed and its zone. Everything else is
worked out from those with Python's zone database.

A timed moment is written like 2026-12-25T13:00:00Z and a day like 2026-12-25.
Written that way, earlier always sorts before later.
"""

import datetime
import functools
import zoneinfo

DAY_FORMAT = "%Y-%m-%d"
CLOCK_FORMAT = "%Y-%m-%dT%H:%M"
UTC_FORMAT = "%Y-%m-%dT%H:%M:%SZ"
ONE_DAY = datetime.timedelta(days=1)
ONE_SECOND = datetime.timedelta(seconds=1)


@functools.cache
def known_time_zones():
    """Returns every IANA zone name this server knows."""
    return frozenset(zoneinfo.available_timezones())


def clock_to_utc(clock_time, time_zone):
    """Turns a clock time like 2026-12-25T14:00 into its UTC moment.

    A time that the spring change skips moves forward by the skipped hour. A
    time that comes twice in autumn means the first one."""
    local = datetime.datetime.strptime(clock_time, CLOCK_FORMAT)
    # Python does both of these for a time without a "fold".
    local = local.replace(tzinfo=zoneinfo.ZoneInfo(time_zone))
    return format_utc(local)


def day_start_in_utc(day, time_zone):
    """Returns the UTC moment when a day like 2026-12-25 starts in a zone."""
    return clock_to_utc(f"{day}T00:00", time_zone)


def moments_of_instance(instance, time_zone):
    """Returns the start and end of an Instance of the API as UTC moments. A whole
    day starts at the person's midnight."""
    if not instance["all_day"]:
        return instance["start"], instance["end"]
    return day_start_in_utc(instance["start"], time_zone), day_start_in_utc(instance["end"], time_zone)


def when_it_happens(event):
    """Returns an event's start and end: UTC moments, or days for all_day."""
    if event.all_day:
        return event.start, event.end
    end_time_zone = event.end_time_zone or event.time_zone
    return clock_to_utc(event.start, event.time_zone), clock_to_utc(event.end, end_time_zone)


def utc_to_clock(moment, time_zone):
    """Turns a UTC datetime into the clock time in a zone, as a datetime without one."""
    return moment.astimezone(zoneinfo.ZoneInfo(time_zone)).replace(tzinfo=None, fold=0)


def format_utc(moment):
    """Writes a moment in the API's form."""
    return moment.astimezone(datetime.UTC).strftime(UTC_FORMAT)


def offset_minutes(moment, time_zone):
    """Returns how far a zone's clocks are ahead of UTC at a moment."""
    offset = moment.astimezone(zoneinfo.ZoneInfo(time_zone)).utcoffset()
    # Offsets from before about 1970 can have seconds. The app shows minutes.
    return round(offset.total_seconds() / 60)


def list_offsets(time_zone, first_day, last_day):
    """Returns the offset at first_day and each change until last_day."""
    moment = datetime.datetime.combine(first_day, datetime.time(), datetime.UTC)
    end = datetime.datetime.combine(last_day, datetime.time(), datetime.UTC)
    offset = offset_minutes(moment, time_zone)
    offsets = [{"from": format_utc(moment), "offset_minutes": offset}]
    while moment < end:
        next_moment = moment + ONE_DAY
        next_offset = offset_minutes(next_moment, time_zone)
        if next_offset != offset:
            changed_at = _find_change(time_zone, moment, next_moment)
            offsets.append({"from": format_utc(changed_at), "offset_minutes": next_offset})
        moment = next_moment
        offset = next_offset
    return offsets


def _find_change(time_zone, before, after):
    """Returns the second between two moments at which the offset changes."""
    old_offset = offset_minutes(before, time_zone)
    while after - before > ONE_SECOND:
        middle = before + (after - before) // 2
        middle = middle.replace(microsecond=0)
        if offset_minutes(middle, time_zone) == old_offset:
            before = middle
        else:
            after = middle
    return after
