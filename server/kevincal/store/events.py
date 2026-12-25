"""Events, and the times they happen."""

import dataclasses
import json
import time

from ..models import Event
from ..times import day_start_in_utc, when_it_happens
from .calendars import NotFound

SEALED_FIELDS = ("title", "description", "location", "colour")

# Merging these one by one could make an event that ends before it starts.
TIME_FIELDS = {"all_day", "start", "end", "time_zone", "end_time_zone"}


class ChangedElsewhere(Exception):
    """Someone changed one of the same fields since. Holds the event as it is."""

    def __init__(self, event):
        super().__init__()
        self.event = event


class DeletedElsewhere(ChangedElsewhere):
    """The event was deleted since."""


class EventStore:
    """Reads and writes the events and instances tables.

    Every method takes the person who asks, and answers for them only."""

    def __init__(self, database, calendars):
        self.database = database
        self.calendars = calendars

    def get(self, user_id, event_id):
        """Returns an event that is not deleted."""
        row = self._row(user_id, event_id)
        if row["deleted_at"] is not None:
            raise NotFound()
        return self._read(row)

    def create(self, user_id, event):
        """Saves a new event. Returns (event, whether it is new).

        An event that is already there came from an earlier try."""
        with self.database.transaction():
            if self.database.row("SELECT 1 FROM events WHERE id = ?", (event.id,)):
                return self._read(self._row(user_id, event.id)), False
            self._require_calendar(user_id, event.calendar_id)
            self._write(event, field_revisions={})
        return event, True

    def change(self, user_id, event_id, base_revision, make_changed):
        """Changes an event that the person saw at base_revision.

        make_changed takes the event as it is now and returns the changed one.
        Raises ChangedElsewhere when that would undo someone else's change."""
        with self.database.transaction():
            row = self._row(user_id, event_id)
            event = self._read(row)
            if row["deleted_at"] is not None:
                raise DeletedElsewhere(event)
            changed_event = make_changed(event)
            changed_fields = _list_changed_fields(event, changed_event)
            field_revisions = json.loads(row["field_revisions"])
            for field in _list_compared_fields(changed_fields):
                if field_revisions.get(field, 1) > base_revision:
                    raise ChangedElsewhere(event)
            if not changed_fields:
                return event
            self._require_calendar(user_id, changed_event.calendar_id)
            changed_event = dataclasses.replace(changed_event, revision=event.revision + 1)
            for field in changed_fields:
                field_revisions[field] = changed_event.revision
            self._write(changed_event, field_revisions)
        return changed_event

    def delete(self, user_id, event_id):
        """Deletes an event. It keeps its row, so it can be restored."""
        with self.database.transaction():
            row = self._row(user_id, event_id)
            if row["deleted_at"] is not None:
                return
            self.database.execute(
                "UPDATE events SET deleted_at = ? WHERE id = ?", (int(time.time()), event_id))
            self.database.execute("DELETE FROM instances WHERE event_id = ?", (event_id,))

    def restore(self, user_id, event_id):
        """Undoes a delete."""
        with self.database.transaction():
            event = self._read(self._row(user_id, event_id))
            self.database.execute("UPDATE events SET deleted_at = NULL WHERE id = ?", (event_id,))
            self._write_instances(event)
        return event

    def list_instances(self, user_id, first_day, day_after, time_zone):
        """Returns what happens from first_day until before day_after.

        The days are ISO dates in the given time zone."""
        range_start = day_start_in_utc(first_day, time_zone)
        range_end = day_start_in_utc(day_after, time_zone)
        rows = self.database.rows(
            "SELECT instances.starts, instances.ends, events.* FROM instances "
            "JOIN events ON events.id = event_id "
            "JOIN calendar_users ON calendar_users.calendar_id = instances.calendar_id "
            "WHERE user_id = :user_id AND ("
            "  (instances.all_day AND starts < :day_after AND ends > :first_day) OR "
            # An event without a length still happens when it starts.
            "  (NOT instances.all_day AND starts < :range_end AND (ends > :range_start OR starts = :range_start))) "
            "ORDER BY starts, ends DESC, events.id",
            {"user_id": user_id, "first_day": first_day, "day_after": day_after,
             "range_start": range_start, "range_end": range_end})
        return [self._read_instance(row) for row in rows]

    def _row(self, user_id, event_id):
        """Returns an event's row, deleted or not, if the person may see it."""
        row = self.database.row("SELECT * FROM events WHERE id = ?", (event_id,))
        if row is None or self.calendars.role_for(user_id, row["calendar_id"]) is None:
            raise NotFound()
        return row

    def _require_calendar(self, user_id, calendar_id):
        """Raises NotFound unless the person has the calendar."""
        if self.calendars.role_for(user_id, calendar_id) is None:
            raise NotFound()

    def _write(self, event, field_revisions):
        """Saves an event over the one it replaces."""
        words = {name: getattr(event, name) for name in SEALED_FIELDS}
        values = {
            "id": event.id,
            "calendar_id": event.calendar_id,
            "all_day": event.all_day,
            "start_local": event.start,
            "end_local": event.end,
            "time_zone": event.time_zone,
            "end_time_zone": event.end_time_zone,
            "status": event.status,
            "busy": event.busy,
            "visibility": event.visibility,
            "revision": event.revision,
            "field_revisions": json.dumps(field_revisions),
            "data": self.database.seal_json(words, _data_place(event.id)),
        }
        columns = ", ".join(values)
        places = ", ".join(":" + name for name in values)
        self.database.execute(f"INSERT OR REPLACE INTO events ({columns}) VALUES ({places})", values)
        self._write_instances(event)

    def _write_instances(self, event):
        """Works out again when an event happens."""
        self.database.execute("DELETE FROM instances WHERE event_id = ?", (event.id,))
        starts, ends = when_it_happens(event)
        self.database.execute(
            "INSERT INTO instances (event_id, calendar_id, all_day, starts, ends) VALUES (?, ?, ?, ?, ?)",
            (event.id, event.calendar_id, event.all_day, starts, ends))

    def _read(self, row):
        """Turns a row of the events table into an Event."""
        words = self.database.open_json(row["data"], _data_place(row["id"]))
        return Event(
            id=row["id"],
            calendar_id=row["calendar_id"],
            all_day=bool(row["all_day"]),
            start=row["start_local"],
            end=row["end_local"],
            time_zone=row["time_zone"],
            end_time_zone=row["end_time_zone"],
            busy=bool(row["busy"]),
            visibility=row["visibility"],
            status=row["status"],
            revision=row["revision"],
            **words)

    def _read_instance(self, row):
        """Returns an Instance of the API."""
        event = self._read(row)
        return {
            "event_id": event.id,
            "calendar_id": event.calendar_id,
            "title": event.title,
            "location": event.location,
            "colour": event.colour,
            "all_day": event.all_day,
            "start": row["starts"],
            "end": row["ends"],
            "status": event.status,
            "busy": event.busy,
        }


def _list_changed_fields(event, changed_event):
    """Returns the names of the fields that differ."""
    changed_fields = []
    for field in dataclasses.fields(Event):
        if getattr(event, field.name) != getattr(changed_event, field.name):
            changed_fields.append(field.name)
    return changed_fields


def _list_compared_fields(changed_fields):
    """Returns the fields that no one else may have changed.

    The times of an event count as one field."""
    compared_fields = set(changed_fields)
    if compared_fields & TIME_FIELDS:
        compared_fields |= TIME_FIELDS
    return compared_fields


def _data_place(event_id):
    """Returns where an event's sealed words live."""
    return f"events:{event_id}:data"
