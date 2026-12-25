"""Repeating events: which occurrences a rule gives.

A rule is the RRULE of RFC 5545, like FREQ=WEEKLY;BYDAY=MO. It works on clock
times, so 9:00 every Monday stays 9:00 when the clocks change. UNTIL is a day
that counts itself.

An occurrence is named by the start it has by the rule, written like the
event's own start. That name stays the same when the occurrence is moved.
"""

import dataclasses
import datetime

from dateutil.rrule import rrulestr

from .times import CLOCK_FORMAT, DAY_FORMAT, ONE_DAY

RULE_DAY_FORMAT = "%Y%m%d"
END_OF_DAY = datetime.time(23, 59, 59)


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


def list_by_rule(event, last_day):
    """Returns the occurrences until last_day, a date, deleted ones too.

    The event's own start always counts, even when the rule skips it."""
    first = read_time(event.start)
    end = datetime.datetime.combine(last_day, END_OF_DAY)
    occurrences = []
    for occurrence in rrulestr(_rule_for_dateutil(event.rrule), dtstart=first):
        if occurrence > end:
            break
        occurrences.append(write_time(occurrence, event.all_day))
    if first <= end and event.start not in occurrences[:1]:
        occurrences.insert(0, event.start)
    return occurrences


def has_more(event, last_day):
    """Returns whether the rule gives an occurrence after last_day."""
    end = datetime.datetime.combine(last_day, END_OF_DAY)
    rule = rrulestr(_rule_for_dateutil(event.rrule), dtstart=read_time(event.start))
    return rule.after(end) is not None


def list_occurrences(event, last_day):
    """Returns the occurrences until last_day that were not deleted."""
    deleted = set(event.exdates)
    return [occurrence for occurrence in list_by_rule(event, last_day) if occurrence not in deleted]


def count_before(event, recurrence_id):
    """Returns how many occurrences the rule itself gives before one of them."""
    end = read_time(recurrence_id)
    count = 0
    for occurrence in rrulestr(_rule_for_dateutil(event.rrule), dtstart=read_time(event.start)):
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


def end_before(rule, recurrence_id):
    """Returns the rule with its last day before that of an occurrence."""
    parts = read_rule(rule)
    parts.pop("COUNT", None)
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
        parts["COUNT"] = str(int(parts["COUNT"]) - used_count)
    return write_rule(parts)


def read_time(text):
    """Reads a clock time or a day. A day is its 00:00."""
    return datetime.datetime.strptime(text, CLOCK_FORMAT if "T" in text else DAY_FORMAT)


def write_time(moment, all_day):
    """Writes a clock time, or a day for an all-day event."""
    return moment.strftime(DAY_FORMAT if all_day else CLOCK_FORMAT)


def _rule_for_dateutil(rule):
    """Returns the rule with UNTIL as the last second of its day."""
    parts = read_rule(rule)
    if "UNTIL" in parts:
        parts["UNTIL"] += "T235959"
    return write_rule(parts)
