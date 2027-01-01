"""Picks the events that Kevin should know about, as he gets them.

A plan is an event, or the next time that a series happens.
"""

import dataclasses
import datetime
import zoneinfo

from ..access import ROLES_THAT_WRITE
from ..kevin.choose import COMMON_WORDS
from ..store.words import list_words
from ..times import ONE_DAY, UTC_FORMAT, day_start_in_utc, format_utc

# Kevin gets ready for a plan some days ahead. Later ones are sent in time.
DAYS_AHEAD = 60

# What happens more often than once a week is a routine: nobody packs for it.
DAYS_BETWEEN_PLANS = 6

# Kevin reads no more of an item than this.
MOST_LETTERS = 6000

# A question about one event needs no longer list than this, of each kind.
MOST_FOUND = 10

# Some found events may not be shown, so more are looked at than are given.
MOST_LOOKED_AT = 100


@dataclasses.dataclass(frozen=True)
class Plan:
    """What Kevin gets of an event. starts and ends are UTC moments."""

    id: str
    starts: str
    ends: str
    text: str
    is_own_words: bool

    def describe(self):
        """Returns all of it as text, to see later whether it changed."""
        return "\n".join((self.starts, self.ends, str(self.is_own_words), self.text))


class PlanFinder:
    """Finds the plans of one person."""

    def __init__(self, database, calendars, events, subscriptions):
        self.database = database
        self.calendars = calendars
        self.events = events
        self.subscriptions = subscriptions

    def list(self, user_id, time_zone, now):
        """Returns the person's plans of the coming weeks, the first one first.

        now is a UTC datetime."""
        today = now.astimezone(zoneinfo.ZoneInfo(time_zone)).date()
        day_after = today + datetime.timedelta(days=DAYS_AHEAD)
        instances = self.events.instances.list(
            user_id, today.isoformat(), day_after.isoformat(), time_zone)
        calendar_ids = self._list_own_calendars(user_id)
        coming = {}
        for instance in instances:
            if instance["calendar_id"] not in calendar_ids or not _is_plan(instance):
                continue
            starts, ends = _find_moments(instance, time_zone)
            if ends > format_utc(now):
                plan_id = instance["series_id"] or instance["event_id"]
                coming.setdefault(plan_id, []).append((starts, ends, instance))
        plans = []
        for plan_id, times in coming.items():
            if _is_routine(times):
                continue
            starts, ends, instance = times[0]
            event = self.events.get(user_id, instance["event_id"])
            if self._is_secret_of_others(user_id, event):
                continue
            is_own_words = self.events.authors.is_only_author(user_id, event.id)
            plans.append(Plan(plan_id, starts, ends, _put_together(event), is_own_words))
        return plans

    def list_day(self, user_id, time_zone, day):
        """Returns the title and start of all that is on one day. A whole day has
        only its date as the start."""
        day_after = day + ONE_DAY
        instances = self.events.instances.list(
            user_id, day.isoformat(), day_after.isoformat(), time_zone)
        return self._describe_plans(user_id, instances)

    def find_by_words(self, user_id, time_zone, words, now):
        """Returns the title and start of the events with all these words. When
        there are none, of those with any: "dentist appointment" can be just
        "Dentist". now is a UTC datetime."""
        event_ids = self.events.search(user_id, words)
        plans = self._list_nearest_plans(user_id, time_zone, event_ids, now)
        if plans:
            return plans
        found_ids = set()
        for word in list_words(words):
            if len(word) > 2 and word not in COMMON_WORDS:
                found_ids.update(self.events.search(user_id, word))
        return self._list_nearest_plans(user_id, time_zone, sorted(found_ids), now)

    def _list_nearest_plans(self, user_id, time_zone, event_ids, now):
        """Returns the plans among these events: when each happens next, the
        soonest first, then when each happened last."""
        upcoming, earlier = self.events.instances.list_nearest(
            user_id, event_ids, now, (None, None), time_zone, MOST_LOOKED_AT)
        coming_plans = self._describe_plans(user_id, upcoming)
        past_plans = self._describe_plans(user_id, earlier)
        return coming_plans[:MOST_FOUND] + past_plans[:MOST_FOUND]

    def _describe_plans(self, user_id, instances):
        """Returns the title and start of those instances that Kevin may know."""
        calendar_ids = self._list_own_calendars(user_id)
        plans = []
        for instance in instances:
            if instance["calendar_id"] not in calendar_ids or not _is_plan(instance):
                continue
            event = self.events.get(user_id, instance["event_id"])
            if self._is_secret_of_others(user_id, event):
                continue
            plans.append({"title": instance["title"], "start": instance["start"]})
        return plans

    def _list_own_calendars(self, user_id):
        """Returns the calendars whose plans are the person's: those they can
        write in and their subscriptions, but no public holidays."""
        calendar_ids = set()
        for calendar_id, role in self.calendars.list_roles(user_id).items():
            if role not in ROLES_THAT_WRITE:
                continue
            subscription = self.subscriptions.find(calendar_id)
            if subscription is None or subscription[1].holidays is None:
                calendar_ids.add(calendar_id)
        return calendar_ids

    def _is_secret_of_others(self, user_id, event):
        """Returns whether an event is private and can be somebody else's."""
        if event.visibility != "private":
            return False
        if self.events.authors.is_only_author(user_id, event.id):
            return False
        return self._has_other_writers(user_id, event.calendar_id)

    def _has_other_writers(self, user_id, calendar_id):
        """Returns whether an event of a calendar can be somebody else's."""
        rows = self.database.rows(
            "SELECT role FROM calendar_users WHERE calendar_id = ? AND user_id != ?",
            (calendar_id, user_id))
        return any(row["role"] in ROLES_THAT_WRITE for row in rows)


def _put_together(event):
    """Returns the words of an event for Kevin."""
    lines = [event.title]
    if event.location:
        lines.append("Place: " + event.location)
    if event.description:
        lines.append(event.description)
    return "\n".join(lines)[:MOST_LETTERS]


def _is_plan(instance):
    """Returns whether an instance says what will happen."""
    if instance["status"] == "cancelled" or instance["my_answer"] == "declined":
        return False
    return bool(instance["title"].strip()) and not instance["details_hidden"]


def _find_moments(instance, time_zone):
    """Returns the start and end as UTC moments. A whole day starts at the
    person's midnight, which tells the inbox that it is one."""
    if not instance["all_day"]:
        return instance["start"], instance["end"]
    return day_start_in_utc(instance["start"], time_zone), day_start_in_utc(instance["end"], time_zone)


def _is_routine(times):
    """Returns whether the next two times of a plan are close to each other."""
    if len(times) < 2:
        return False
    first_start = datetime.datetime.strptime(times[0][0], UTC_FORMAT)
    second_start = datetime.datetime.strptime(times[1][0], UTC_FORMAT)
    return second_start - first_start < DAYS_BETWEEN_PLANS * ONE_DAY
