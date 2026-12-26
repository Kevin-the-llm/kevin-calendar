"""Picks the events that Kevin should know about, as he gets them.

A plan is an event, or the next time that a series happens.
"""

import dataclasses
import datetime
import zoneinfo

from ..access import ROLES_THAT_WRITE
from ..times import ONE_DAY, UTC_FORMAT, day_start_in_utc, format_utc

# Kevin gets ready for a plan some days ahead. Later ones are sent in time.
DAYS_AHEAD = 60

# What happens more often than once a week is a routine: nobody packs for it.
DAYS_BETWEEN_PLANS = 6

# Kevin reads no more of an item than this.
MOST_LETTERS = 6000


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
            if not _is_routine(times):
                starts, ends, instance = times[0]
                plans.append(self._make_plan(user_id, plan_id, starts, ends, instance))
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

    def _make_plan(self, user_id, plan_id, starts, ends, instance):
        """Puts the words of an event together for Kevin."""
        event = self.events.get(user_id, instance["event_id"])
        lines = [event.title]
        if event.location:
            lines.append("Place: " + event.location)
        if event.description:
            lines.append(event.description)
        text = "\n".join(lines)[:MOST_LETTERS]
        return Plan(plan_id, starts, ends, text, self._is_own_words(event))

    def _is_own_words(self, event):
        """Returns whether nobody else can have written the event."""
        if self.subscriptions.find(event.calendar_id) is not None:
            return False
        rows = self.database.rows(
            "SELECT role FROM calendar_users WHERE calendar_id = ?", (event.calendar_id,))
        writers = [row for row in rows if row["role"] in ROLES_THAT_WRITE]
        if len(writers) > 1:
            return False
        origin = self.database.row(
            "SELECT 1 FROM event_origins WHERE event_id IN (?, ?)", (event.id, event.series_id))
        return origin is None


def _is_plan(instance):
    """Returns whether an instance says what will happen."""
    is_cancelled = instance["status"] == "cancelled"
    return bool(instance["title"].strip()) and not instance["details_hidden"] and not is_cancelled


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
