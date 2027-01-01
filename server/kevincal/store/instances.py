"""The times that events happen, worked out ahead so that a list is quick."""

import datetime
import json
import operator
import zoneinfo

from ..access import hide_details, sees_details
from ..repeats import has_more, list_occurrences, occurrence_of
from ..times import (
    DAY_FORMAT,
    ONE_DAY,
    ONE_SECOND,
    day_start_in_utc,
    format_utc,
    utc_to_clock,
    when_it_happens,
)

DAYS_AHEAD = 3 * 366

# A series is written out further when this much of its time ahead is used up.
DAYS_BEFORE_EXTENDING = 30

# :event_ids is JSON, or null for all events.
IS_ASKED_FOR = "(:event_ids IS NULL OR events.id IN (SELECT value FROM json_each(:event_ids)))"

# An event without a length still happens when it starts.
IS_IN_RANGE = (
    "((instances.all_day AND starts < :day_after AND ends > :first_day) OR "
    " (NOT instances.all_day AND starts < :range_end "
    "  AND (ends > :range_start OR starts = :range_start)))")

# The guests of a series count for its changed occurrences too.
MY_ANSWER = (
    "(SELECT my_answer FROM invitations "
    "WHERE invitations.event_id = COALESCE(events.series_id, events.id)) AS my_answer")

FIRST_DAY = "1900-01-01"

# For a series that is written out to its end.
WHOLE_SERIES = "9999-12-31"


class InstanceStore:
    """Reads and writes the instances table.

    read_event turns a row of the events table into an Event."""

    def __init__(self, database, changes, read_event, reminders, today=datetime.date.today):
        self.database = database
        self.changes = changes
        self.read_event = read_event
        self.reminders = reminders
        self.today = today

    def write(self, event_id):
        """Works out again when an event happens, with its changed occurrences."""
        self.changes.add_events(event_id)
        self.database.execute(
            "DELETE FROM instances WHERE event_id = :id "
            "OR event_id IN (SELECT id FROM events WHERE series_id = :id)", {"id": event_id})
        row = self.database.row("SELECT * FROM events WHERE id = ?", (event_id,))
        if row["deleted_at"] is not None:
            return
        event = self.read_event(row)
        if event.rrule is None:
            self._insert(event, None)
            return
        horizon = self.today() + datetime.timedelta(days=DAYS_AHEAD)
        occurrences = list_occurrences(event, horizon)
        for occurrence, recurrence_id in self._with_changes(event, occurrences):
            self._insert(occurrence, recurrence_id)
        written_until = WHOLE_SERIES
        if has_more(event, horizon):
            written_until = horizon.isoformat()
        self.database.execute(
            "UPDATE events SET written_until = ? WHERE id = ?", (written_until, event_id))

    def extend(self):
        """Writes long series out further, as time passes. Returns how many."""
        soon = self.today() + datetime.timedelta(days=DAYS_AHEAD - DAYS_BEFORE_EXTENDING)
        rows = self.database.rows(
            "SELECT id FROM events WHERE rrule IS NOT NULL AND deleted_at IS NULL AND written_until < ?",
            (soon.isoformat(),))
        for row in rows:
            with self.database.transaction():
                self.write(row["id"])
        return len(rows)

    def list(self, user_id, first_day, day_after, time_zone, event_ids=None):
        """Returns what happens from first_day until before day_after.

        The days are ISO dates in the given time zone. event_ids leaves out all
        other events. A series in it brings its changed occurrences along."""
        values = {
            "user_id": user_id,
            "event_ids": None if event_ids is None else json.dumps(event_ids),
            "first_day": first_day,
            "day_after": day_after,
            "range_start": day_start_in_utc(first_day, time_zone),
            "range_end": day_start_in_utc(day_after, time_zone),
        }
        rows = self.database.rows(
            f"SELECT events.*, {MY_ANSWER}, role, instances.starts, instances.ends, instances.occurrence FROM instances "
            "JOIN events ON events.id = event_id "
            "JOIN calendar_users ON calendar_users.calendar_id = events.calendar_id "
            f"WHERE user_id = :user_id AND {IS_ASKED_FOR} AND {IS_IN_RANGE}", values)
        instances = []
        for row in rows:
            event = self.read_event(row)
            instances.append(
                make_instance(event, row, row["starts"], row["ends"], row["occurrence"]))
        instances += self._list_unwritten(values)
        self._add_reminders(user_id, instances)
        instances.sort(key=operator.itemgetter("start", "event_id"))
        return instances

    def list_ids_in_range(self, calendar_id, starts_at, ends_at, time_zone):
        """Returns the ids of the events in a calendar that happen between two UTC
        datetimes. The days of all-day events are those of the time zone."""
        # The last moment that counts is just before ends_at.
        last_moment = ends_at - ONE_SECOND
        values = {
            "calendar_id": calendar_id,
            "first_day": utc_to_clock(starts_at, time_zone).strftime(DAY_FORMAT),
            "day_after": (utc_to_clock(last_moment, time_zone) + ONE_DAY).strftime(DAY_FORMAT),
            "range_start": format_utc(starts_at),
            "range_end": format_utc(ends_at),
        }
        # A series that isn't written out so far counts as well: it goes on.
        rows = self.database.rows(
            "SELECT COALESCE(series_id, id) AS id FROM instances JOIN events ON events.id = event_id "
            f"WHERE instances.calendar_id = :calendar_id AND {IS_IN_RANGE} "
            "UNION SELECT id FROM events WHERE calendar_id = :calendar_id AND rrule IS NOT NULL "
            "AND deleted_at IS NULL AND written_until < :day_after", values)
        return [row["id"] for row in rows]

    def list_nearest(self, user_id, event_ids, now, days, time_zone, most):
        """Returns (upcoming, earlier): when each event happens next, and when it
        happened last.

        now is a UTC datetime. days is (first day, day after the last), which are
        ISO dates or None. Each list has at most this many instances."""
        first_day, day_after = days
        first_day = first_day or FIRST_DAY
        day_after = day_after or WHOLE_SERIES
        values = {
            "user_id": user_id,
            "event_ids": json.dumps(event_ids),
            "now": format_utc(now),
            "today": now.astimezone(zoneinfo.ZoneInfo(time_zone)).date().isoformat(),
            "first_day": first_day,
            "day_after": day_after,
            "range_start": day_start_in_utc(first_day, time_zone),
            "range_end": day_start_in_utc(day_after, time_zone),
            "most": most,
        }
        upcoming = self._list_one_each("MIN(starts)", "NOT is_over", "starts", values)
        earlier = self._list_one_each("MAX(starts)", "is_over", "starts DESC", values)
        self._add_reminders(user_id, upcoming + earlier)
        return upcoming, earlier

    def _list_one_each(self, which, condition, order, values):
        """Returns one instance of each event. SQLite takes the other columns from
        the row that has the smallest or largest start."""
        rows = self.database.rows(
            f"SELECT events.*, {MY_ANSWER}, role, nearest.* FROM ("
            f"  SELECT event_id, {which} AS starts, ends, occurrence FROM ("
            "    SELECT *, CASE WHEN all_day THEN ends <= :today ELSE ends <= :now END AS is_over "
            f"    FROM instances WHERE event_id IN (SELECT value FROM json_each(:event_ids)) AND {IS_IN_RANGE}) "
            f"  WHERE {condition} GROUP BY event_id) AS nearest "
            "JOIN events ON events.id = event_id "
            "JOIN calendar_users ON calendar_users.calendar_id = events.calendar_id AND user_id = :user_id "
            f"ORDER BY {order} LIMIT :most", values)
        instances = []
        for row in rows:
            event = self.read_event(row)
            instances.append(
                make_instance(event, row, row["starts"], row["ends"], row["occurrence"]))
        return instances

    def _add_reminders(self, user_id, instances):
        """Adds the person's own reminders to each instance."""
        event_ids = set()
        for instance in instances:
            event_ids.update((instance["event_id"], instance["series_id"]))
        own_reminders = self.reminders.get_all(user_id, list(event_ids))
        for instance in instances:
            instance["reminders"] = own_reminders.find(instance["event_id"], instance["series_id"])

    def _list_unwritten(self, values):
        """Returns the instances in a range that is further ahead than a series
        is written out."""
        rows = self.database.rows(
            f"SELECT events.*, {MY_ANSWER}, role FROM events "
            "JOIN calendar_users ON calendar_users.calendar_id = events.calendar_id "
            f"WHERE user_id = :user_id AND {IS_ASKED_FOR} AND rrule IS NOT NULL AND deleted_at IS NULL "
            "AND written_until < :day_after", values)
        # A day more, for zones that are behind the person's own.
        last_day = datetime.date.fromisoformat(values["day_after"]) + ONE_DAY
        instances = []
        for row in rows:
            event = self.read_event(row)
            occurrences = []
            for occurrence in list_occurrences(event, last_day):
                if occurrence[:len(WHOLE_SERIES)] > row["written_until"]:
                    occurrences.append(occurrence)
            for occurrence, recurrence_id in self._with_changes(event, occurrences):
                starts, ends = when_it_happens(occurrence)
                if _is_in_range(occurrence, starts, ends, values):
                    instances.append(
                        make_instance(occurrence, row, starts, ends, recurrence_id))
        return instances

    def _with_changes(self, series, occurrences):
        """Returns (event, recurrence id) for each occurrence that is not deleted.

        An occurrence that was changed by itself comes with its own event."""
        rows = self.database.rows("SELECT * FROM events WHERE series_id = ?", (series.id,))
        changed_rows = {row["recurrence_id"]: row for row in rows}
        found = []
        for recurrence_id in occurrences:
            row = changed_rows.get(recurrence_id)
            if row is None:
                found.append((occurrence_of(series, recurrence_id), recurrence_id))
            elif row["deleted_at"] is None:
                found.append((self.read_event(row), recurrence_id))
        return found

    def _insert(self, event, recurrence_id):
        """Saves one time that an event happens."""
        starts, ends = when_it_happens(event)
        self.database.execute(
            "INSERT INTO instances (event_id, calendar_id, all_day, starts, ends, occurrence) "
            "VALUES (?, ?, ?, ?, ?, ?)",
            (event.id, event.calendar_id, event.all_day, starts, ends, recurrence_id))


def _is_in_range(event, starts, ends, values):
    """Returns whether part of an event is in the days that were asked for."""
    if event.all_day:
        return starts < values["day_after"] and ends > values["first_day"]
    is_before_end = starts < values["range_end"]
    return is_before_end and (ends > values["range_start"] or starts == values["range_start"])


def make_instance(event, row, starts, ends, recurrence_id):
    """Returns an Instance of the API as the role in row sees it, still without
    the reminders."""
    role = row["role"]
    details_hidden = not sees_details(role, event)
    event = hide_details(role, event)
    series_id = event.series_id
    if event.rrule is not None:
        series_id = event.id
    return {
        "event_id": event.id,
        "calendar_id": event.calendar_id,
        "title": event.title,
        "location": event.location,
        "colour": event.colour,
        "all_day": event.all_day,
        "start": starts,
        "end": ends,
        "status": event.status,
        "busy": event.busy,
        "kind": event.kind,
        "details_hidden": details_hidden,
        "my_answer": None if details_hidden else row["my_answer"],
        "series_id": series_id,
        "recurrence_id": recurrence_id,
    }
