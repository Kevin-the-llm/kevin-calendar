"""Picks what Kevin gets to see for a question.

Plain rules read which days the question is about, and the search finds events by
its words. Everything comes from the same lists as the person's own screens, so an
event that is hidden from them reaches Kevin as "Busy" too.
"""

import calendar
import dataclasses
import datetime

from ..access import ROLES_THAT_WRITE
from ..store.words import list_words
from ..times import DAY_FORMAT, ONE_DAY, UTC_FORMAT, utc_to_clock

MOST_EVENTS = 200
MOST_FOUND_BY_WORDS = 20
MOST_SEARCHED_WORDS = 12
DAYS_WITHOUT_A_HINT = 14
MOST_DAYS_OF_FREE_TIME = 31

FREE_FROM = datetime.time(8)
FREE_UNTIL = datetime.time(22)
SHORTEST_FREE_TIME = datetime.timedelta(minutes=30)

WEEKDAYS = ("monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday")
MONTHS = ("january", "february", "march", "april", "may", "june", "july",
          "august", "september", "october", "november", "december")
FIRST_WEEKDAYS = {"monday": 0, "saturday": 5, "sunday": 6}

# Words that would find events that have nothing to do with the question.
COMMON_WORDS = frozenset("""
about after again all and any anything appointment are around before between book busy
calendar can could day days did does doing event events ever every far first for free from
going had happening has have hour hours how last late later long many meeting meetings
minute minutes month months more much next not now off often our out over past plan plans
schedule should since some sum summary than that the their then there these they thing
things this time times today tomorrow tonight two until upcoming visit was week weekend
weeks were what when where which while who will with would year yesterday you your
""".split()) | frozenset(WEEKDAYS) | frozenset(MONTHS)


@dataclasses.dataclass(frozen=True)
class CalendarLine:
    """One event for Kevin. start and end are in the person's zone, or days."""

    instance: dict
    calendar_name: str
    start: datetime.date
    end: datetime.date

    @property
    def title(self):
        return self.instance["title"]

    @property
    def location(self):
        return self.instance["location"]

    @property
    def all_day(self):
        return self.instance["all_day"]


@dataclasses.dataclass(frozen=True)
class DayWithFreeTime:
    """When a person is free on a day: (start, end) clock times."""

    day: datetime.date
    slots: list


class EventChooser:
    """Finds the events and the free time that a question is about."""

    def __init__(self, calendars, events):
        self.calendars = calendars
        self.events = events

    def choose(self, user_id, question, now, time_zone, week_start):
        """Returns (CalendarLines, DaysWithFreeTime). now is a UTC datetime."""
        clock_now = utc_to_clock(now, time_zone)
        first_day, day_after = find_days(question, clock_now.date(), week_start)
        in_range = self.events.instances.list(
            user_id, first_day.isoformat(), day_after.isoformat(), time_zone)
        by_words = self._find_by_words(user_id, question, now, time_zone)

        calendars = {own.id: own for own in self.calendars.list(user_id, time_zone)}
        lines = []
        for instance in _merge(in_range, by_words, now):
            name = calendars[instance["calendar_id"]].name
            lines.append(_make_line(instance, name, time_zone))
        taken = []
        for instance in in_range:
            if _takes_time(instance, calendars[instance["calendar_id"]]):
                line = _make_line(instance, "", time_zone)
                taken.append((line.start, line.end))
        return lines, list_free_time(taken, first_day, day_after, clock_now)

    def _find_by_words(self, user_id, question, now, time_zone):
        """Returns when events with a word of the question are next, and were last."""
        event_ids = set()
        words = [word for word in list_words(question) if len(word) > 2 and word not in COMMON_WORDS]
        for word in words[:MOST_SEARCHED_WORDS]:
            event_ids.update(self.events.search(user_id, word))
        upcoming, earlier = self.events.instances.list_nearest(
            user_id, sorted(event_ids), now, (None, None), time_zone, MOST_FOUND_BY_WORDS)
        return upcoming + earlier


def find_days(question, today, week_start="monday"):
    """Returns the days a question is about, as (first day, day after the last)."""
    words = list_words(question)
    ranges = []
    for position, word in enumerate(words):
        before = words[position - 1] if position else ""
        found = _find_range(word, before, today, week_start)
        if found is not None:
            ranges.append(found)
    if not ranges:
        return today, today + DAYS_WITHOUT_A_HINT * ONE_DAY
    return min(first for first, _after in ranges), max(after for _first, after in ranges)


def _find_range(word, before, today, week_start):
    """Returns the days that one word means, or None. before is the word before it."""
    if word in ("today", "tonight"):
        return today, today + ONE_DAY
    if word == "tomorrow":
        return today + ONE_DAY, today + 2 * ONE_DAY
    if word == "yesterday":
        return today - ONE_DAY, today
    if word in WEEKDAYS:
        return _find_weekday(WEEKDAYS.index(word), before, today)
    if word == "weekend":
        return _find_weekend(before, today)
    if word == "week":
        days_since_start = (today.weekday() - FIRST_WEEKDAYS[week_start]) % 7
        first_day = _step(today - days_since_start * ONE_DAY, before, 7 * ONE_DAY)
        return first_day, first_day + 7 * ONE_DAY
    if word == "month":
        return _month_range(today.year, today.month + _direction(before))
    if word in MONTHS and not (word == "may" and before not in ("in", "of", "this", "next", "last")):
        return _find_month(MONTHS.index(word) + 1, before, today)
    return None


def _direction(before):
    """Returns 1 for "next week", -1 for "last week" and 0 for "this week"."""
    return {"next": 1, "last": -1}.get(before, 0)


def _step(day, before, length):
    """Moves a day on by "next" and back by "last"."""
    return day + _direction(before) * length


def _find_weekday(weekday, before, today):
    """Returns the next such day. "Next Friday" can mean the one after it, so then
    both are in it."""
    days_ahead = (weekday - today.weekday()) % 7
    day = today + days_ahead * ONE_DAY
    if before == "last":
        days_ago = (today.weekday() - weekday) % 7 or 7
        day = today - days_ago * ONE_DAY
    if before == "next":
        return day, day + 8 * ONE_DAY
    return day, day + ONE_DAY


def _find_weekend(before, today):
    """Returns Saturday and Sunday. On a Sunday this weekend started yesterday."""
    saturday = today + (5 - today.weekday()) * ONE_DAY
    saturday = _step(saturday, before, 7 * ONE_DAY)
    return saturday, saturday + 2 * ONE_DAY


def _find_month(month, before, today):
    """Returns the next such month, which can be this one, or the last that is over."""
    year = today.year
    if before == "last":
        if month >= today.month:
            year -= 1
    elif month < today.month:
        year += 1
    return _month_range(year, month)


def _month_range(year, month):
    """Returns the days of a month. Month 0 is December of the year before."""
    year += (month - 1) // 12
    month = (month - 1) % 12 + 1
    first_day = datetime.date(year, month, 1)
    return first_day, first_day + calendar.monthrange(year, month)[1] * ONE_DAY


def _merge(in_range, by_words, now):
    """Puts the events together in order, each time once. Of too many, those that
    are over go first, and then the ones furthest ahead."""
    by_key = {}
    for instance in in_range + by_words:
        by_key[instance["event_id"], instance["start"]] = instance
    instances = sorted(by_key.values(), key=lambda instance: instance["start"])
    today_or_now = now.strftime(UTC_FORMAT)
    over = [instance for instance in instances if instance["end"] <= today_or_now]
    coming = [instance for instance in instances if instance["end"] > today_or_now][:MOST_EVENTS]
    room = MOST_EVENTS - len(coming)
    return over[max(0, len(over) - room):] + coming


def _make_line(instance, calendar_name, time_zone):
    """Turns an instance of the API into a line for Kevin."""
    times = []
    for name in ("start", "end"):
        if instance["all_day"]:
            times.append(datetime.datetime.strptime(instance[name], DAY_FORMAT).date())
        else:
            moment = datetime.datetime.strptime(instance[name], UTC_FORMAT)
            times.append(utc_to_clock(moment.replace(tzinfo=datetime.UTC), time_zone))
    return CalendarLine(instance, calendar_name, *times)


def _takes_time(instance, event_calendar):
    """Returns whether the person can't do anything else then."""
    is_own = event_calendar.role in ROLES_THAT_WRITE and event_calendar.kind != "subscription"
    return is_own and event_calendar.shown and instance["busy"] and not instance["all_day"]


def list_free_time(taken, first_day, day_after, now):
    """Returns the free time of each day that is not over.

    taken has (start, end) of what takes time. All are clock times in one zone."""
    days = []
    day = max(first_day, now.date())
    last_day = min(day_after, day + MOST_DAYS_OF_FREE_TIME * ONE_DAY)
    while day < last_day:
        start = datetime.datetime.combine(day, FREE_FROM)
        end = datetime.datetime.combine(day, FREE_UNTIL)
        days.append(DayWithFreeTime(day, _list_gaps(taken, max(start, now), end)))
        day += ONE_DAY
    return days


def _list_gaps(taken, start, end):
    """Returns what is left between start and end."""
    gaps = []
    free_from = start
    for taken_from, taken_until in sorted(taken):
        gaps.append((free_from, min(taken_from, end)))
        free_from = max(free_from, taken_until)
    gaps.append((free_from, end))
    return [gap for gap in gaps if gap[1] - gap[0] >= SHORTEST_FREE_TIME]
