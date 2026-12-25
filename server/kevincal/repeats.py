"""Repeating events: which occurrences a rule gives.

A rule is the RRULE of RFC 5545, like FREQ=WEEKLY;BYDAY=MO. It works on clock
times, so 9:00 every Monday stays 9:00 when the clocks change. UNTIL is a day
that counts itself.

An occurrence is named by the start it has by the rule, written like the
event's own start. That name stays the same when the occurrence is moved.
"""

import dataclasses
import datetime
import itertools

from dateutil.rrule import rrulestr

from .times import CLOCK_FORMAT, DAY_FORMAT, ONE_DAY

RULE_DAY_FORMAT = "%Y%m%d"
END_OF_DAY = datetime.time(23, 59, 59)

# For a rule that can happen many times a day. Only an imported event has one.
MOST_WITHIN_DAYS = 5000


def read_rule(rule):
    """Returns the parts of a rule by name. Raises ValueError for other text."""
    parts = {}
    for text in rule.split(";"):
        name, equals, value = text.partition("=")
        if not equals or not value or name in parts:
            raise ValueError("not a repeat rule")
        parts[name] = value
    return parts


def write_rule(parts):
    """Puts the parts of a rule together again."""
    return ";".join(f"{name}={value}" for name, value in parts.items())


def happens_within_days(rule):
    """Returns whether a rule can give several occurrences on one day."""
    parts = read_rule(rule)
    several_times = "," in parts.get("BYHOUR", "") + parts.get("BYMINUTE", "")
    return parts["FREQ"] in ("HOURLY", "MINUTELY") or several_times


def _each_by_rule(event):
    """Goes through what the rule gives, as datetimes. This can go on for ever."""
    occurrences = rrulestr(_rule_for_dateutil(event.rrule), dtstart=read_time(event.start))
    if happens_within_days(event.rrule):
        return itertools.islice(occurrences, MOST_WITHIN_DAYS)
    return iter(occurrences)


def is_cut_off(event):
    """Returns whether a rule gives more than the store works out."""
    if not happens_within_days(event.rrule):
        return False
    occurrences = rrulestr(_rule_for_dateutil(event.rrule), dtstart=read_time(event.start))
    beyond = itertools.islice(occurrences, MOST_WITHIN_DAYS, None)
    return next(beyond, None) is not None


def list_by_rule(event, last_day):
    """Returns the occurrences until last_day, a date, deleted ones too.

    The event's own start always counts, even when the rule skips it. So do the
    extra ones in rdates."""
    end = datetime.datetime.combine(last_day, END_OF_DAY)
    occurrences = []
    for occurrence in _each_by_rule(event):
        if occurrence > end:
            break
        occurrences.append(write_time(occurrence, event.all_day))
    if read_time(event.start) <= end and event.start not in occurrences[:1]:
        occurrences.insert(0, event.start)
    extra_occurrences = [rdate for rdate in event.rdates if read_time(rdate) <= end]
    if extra_occurrences:
        occurrences = sorted({*occurrences, *extra_occurrences})
    return occurrences


def has_more(event, last_day):
    """Returns whether the event has an occurrence after last_day."""
    end = datetime.datetime.combine(last_day, END_OF_DAY)
    if any(read_time(rdate) > end for rdate in event.rdates):
        return True
    return any(occurrence > end for occurrence in _each_by_rule(event))


def list_occurrences(event, last_day):
    """Returns the occurrences until last_day that were not deleted."""
    deleted = set(event.exdates)
    return [occurrence for occurrence in list_by_rule(event, last_day) if occurrence not in deleted]


def count_before(event, recurrence_id):
    """Returns how many occurrences the rule itself gives before one of them."""
    end = read_time(recurrence_id)
    count = 0
    for occurrence in _each_by_rule(event):
        if occurrence >= end:
            break
        count += 1
    return count


def is_by_rule(event, recurrence_id):
    """Returns whether the event has this occurrence, or had it before it was deleted."""
    try:
        last_day = read_time(recurrence_id).date()
    except ValueError:
        return False
    return recurrence_id in list_by_rule(event, last_day)


def occurrence_of(event, recurrence_id):
    """Returns the event with the start and end of one occurrence."""
    length = read_time(event.end) - read_time(event.start)
    end = write_time(read_time(recurrence_id) + length, event.all_day)
    return dataclasses.replace(event, start=recurrence_id, end=end)


def has_ended_before(rule, start):
    """Returns whether a rule's last day is before the event starts."""
    until = read_rule(rule).get("UNTIL")
    return until is not None and until < read_time(start).strftime(RULE_DAY_FORMAT)


def end_before(event, recurrence_id):
    """Returns the event's rule, ending before one of its occurrences."""
    parts = read_rule(event.rrule)
    parts.pop("COUNT", None)
    if happens_within_days(event.rrule):
        # The occurrences before it on the same day stay.
        count = count_before(event, recurrence_id)
        if count > 0:
            parts.pop("UNTIL", None)
            parts["COUNT"] = str(count)
            return write_rule(parts)
    parts["UNTIL"] = (read_time(recurrence_id) - ONE_DAY).strftime(RULE_DAY_FORMAT)
    return write_rule(parts)


def has_same_count(rule, other_rule):
    """Returns whether two rules stop after the same number of times."""
    if rule is None or other_rule is None:
        return False
    count = read_rule(rule).get("COUNT")
    return count is not None and count == read_rule(other_rule).get("COUNT")


def without_first(rule, used_count):
    """Returns the rule for what is left after its first occurrences."""
    parts = read_rule(rule)
    if "COUNT" in parts:
        # An occurrence beside the rule can come after all of the rule's own.
        parts["COUNT"] = str(max(1, int(parts["COUNT"]) - used_count))
    return write_rule(parts)


def read_time(text):
    """Reads a clock time or a day. A day is its 00:00."""
    return datetime.datetime.strptime(text, CLOCK_FORMAT if "T" in text else DAY_FORMAT)


def write_time(moment, all_day):
    """Writes a clock time, or a day for an all-day event."""
    return moment.strftime(DAY_FORMAT if all_day else CLOCK_FORMAT)


def is_same_but_for_end(rule, other_rule):
    """Returns whether two rules differ in nothing but how they end."""
    parts = read_rule(rule)
    other_parts = read_rule(other_rule)
    for name in ("COUNT", "UNTIL"):
        parts.pop(name, None)
        other_parts.pop(name, None)
    return parts == other_parts


def _rule_for_dateutil(rule):
    """Returns the rule with UNTIL as the last second of its day."""
    parts = read_rule(rule)
    if "UNTIL" in parts:
        parts["UNTIL"] += "T235959"
    return write_rule(parts)
