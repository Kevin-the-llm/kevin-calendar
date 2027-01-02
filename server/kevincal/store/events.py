"""Events as they were typed. When they happen is in instances.py."""

import dataclasses
import json
import time

from ..access import sees_details
from ..models import Event
from .authors import AuthorStore
from .calendars import NotAllowed, NotFound
from .files import link_files
from .guests import GuestStore
from .instances import InstanceStore
from .origins import OriginStore
from .reminders import ReminderStore
from .search import SearchIndex, is_match
from .trash import DeletedOccurrenceStore

# An event from before a field was there gets its default from Event.
SEALED_FIELDS = ("title", "description", "location", "video_link", "colour", "kind",
                 "birth_year", "attachments")

# Merging these one by one could make an event that ends before it starts.
TIME_FIELDS = {"all_day", "start", "end", "time_zone", "end_time_zone", "rrule", "exdates", "rdates"}


class ChangedElsewhere(Exception):
    """Someone changed one of the same fields since. Holds the event as it is."""

    def __init__(self, event):
        super().__init__()
        self.event = event


class DeletedElsewhere(ChangedElsewhere):
    """The event was deleted since."""


class WholeSeriesOnly(Exception):
    """One occurrence can't repeat by itself, or be in another calendar. And a
    birthday has no occurrence that is different from the others."""


class EventStore:
    """Reads and writes the events table.

    Every method takes the person who asks, and answers for them only."""

    def __init__(self, database, changes, calendars):
        self.database = database
        self.changes = changes
        self.calendars = calendars
        self.reminders = ReminderStore(database, changes)
        self.words = SearchIndex(database)
        self.origins = OriginStore(database)
        self.guests = GuestStore(database, changes, self.origins)
        self.authors = AuthorStore(database)
        self.deleted_occurrences = DeletedOccurrenceStore(database)
        self.instances = InstanceStore(database, changes, self.read, self.reminders)

    def get(self, user_id, event_id):
        """Returns an event that is not deleted."""
        row = self.find_row(user_id, event_id)
        if row["deleted_at"] is not None:
            raise NotFound()
        return self.read(row)

    def list_by_id(self, user_id, event_ids):
        """Returns those of the events that the person may see and are not deleted."""
        rows = self.database.rows(
            "SELECT events.* FROM events "
            "JOIN calendar_users ON calendar_users.calendar_id = events.calendar_id "
            "WHERE user_id = ? AND deleted_at IS NULL AND id IN (SELECT value FROM json_each(?))",
            (user_id, json.dumps(event_ids)))
        return [self.read(row) for row in rows]

    def search(self, user_id, query, calendar_id=None):
        """Returns the ids of the person's events that have every word of query.

        A word must not give away what is hidden from them."""
        roles = self.calendars.list_roles(user_id)
        event_ids = []
        for row in self.words.find_rows(user_id, query, calendar_id):
            event = self.read(row)
            if sees_details(roles[event.calendar_id], event) and is_match(event, query):
                event_ids.append(row["id"])
        return event_ids

    def index_missing(self):
        """Lets the search find events from before there was one. Returns how many."""
        rows = self.words.list_missing()
        for row in rows:
            with self.database.transaction():
                self.words.write(self.read(row))
        return len(rows)

    def create(self, user_id, event):
        """Saves a new event. Returns (event, whether it is new).

        An event that is already there came from an earlier try."""
        with self.database.transaction():
            if self.database.row("SELECT 1 FROM events WHERE id = ?", (event.id,)):
                return self.read(self.find_row(user_id, event.id)), False
            self.calendars.require_writable(user_id, event.calendar_id)
            self.write(event, field_revisions={}, author_id=user_id)
        return event, True

    def change(self, user_id, event_id, base_revision, make_changed):
        """Changes an event that the person saw at base_revision.

        make_changed takes the event as it is now and returns the changed one.
        Raises ChangedElsewhere when that would undo someone else's change."""
        with self.database.transaction():
            row = self.find_row(user_id, event_id)
            event = self.read(row)
            if row["deleted_at"] is not None:
                raise DeletedElsewhere(event)
            changed_event = make_changed(event)
            if event.series_id and (changed_event.rrule or changed_event.calendar_id != event.calendar_id):
                raise WholeSeriesOnly()
            require_unchanged(row, event, changed_event, base_revision)
            return self.replace(user_id, row, changed_event)

    def replace(self, user_id, row, changed_event):
        """Saves an event over the one in row, with the next revision."""
        next_version = self.make_next_version(row, changed_event)
        if next_version is None:
            return self.read(row)
        self.require_changeable(user_id, self.read(row))
        self.calendars.require_writable(user_id, changed_event.calendar_id)
        next_event, field_revisions = next_version
        self.write(next_event, field_revisions, author_id=user_id)
        return next_event

    def require_changeable(self, user_id, event):
        """Raises an error unless the person may change an event."""
        self.calendars.require_writable(user_id, event.calendar_id)
        if not sees_details(self.calendars.role_for(user_id, event.calendar_id), event):
            raise NotAllowed()

    def make_next_version(self, row, changed_event):
        """Returns (event, field revisions) for a change to the event in row, or
        None when it changes nothing."""
        event = self.read(row)
        changed_fields = list_changed_fields(event, changed_event)
        if not changed_fields:
            return None
        next_event = dataclasses.replace(changed_event, revision=event.revision + 1)
        field_revisions = json.loads(row["field_revisions"])
        for field in changed_fields:
            field_revisions[field] = next_event.revision
        return next_event, field_revisions

    def delete(self, user_id, event_id):
        """Deletes an event. It keeps its row, so it can be restored."""
        with self.database.transaction():
            row = self.find_row(user_id, event_id)
            if row["deleted_at"] is not None:
                return
            self.require_changeable(user_id, self.read(row))
            self.database.execute(
                "UPDATE events SET deleted_at = ? WHERE id = ?", (int(time.time()), event_id))
            self.write_instances(self.read(row))

    def remove(self, event_id):
        """Removes an event of a subscription for good, with its occurrences."""
        with self.database.transaction():
            self.changes.add_events(event_id)
            self.database.execute("DELETE FROM events WHERE id = ?", (event_id,))

    def remove_other_occurrences(self, series_id, recurrence_ids):
        """Removes the changed occurrences of a series but these. Returns whether
        there were any. Call write_instances() after it."""
        condition = "series_id = ? AND recurrence_id NOT IN (SELECT value FROM json_each(?))"
        values = (series_id, json.dumps(recurrence_ids))
        if self.database.row(f"SELECT 1 FROM events WHERE {condition}", values) is None:
            return False
        self.changes.add_events(series_id)
        self.database.execute(f"DELETE FROM events WHERE {condition}", values)
        return True

    def restore(self, user_id, event_id):
        """Undoes a delete."""
        with self.database.transaction():
            event = self.read(self.find_row(user_id, event_id))
            self.require_changeable(user_id, event)
            self.database.execute("UPDATE events SET deleted_at = NULL WHERE id = ?", (event_id,))
            self.write_instances(event)
        return event

    def write_instances(self, event):
        """Works out again when an event happens, or the series it is part of."""
        self.instances.write(event.series_id or event.id)

    def find_row(self, user_id, event_id):
        """Returns an event's row, deleted or not, if the person may see it."""
        row = self.database.row("SELECT * FROM events WHERE id = ?", (event_id,))
        if row is None or self.calendars.role_for(user_id, row["calendar_id"]) is None:
            raise NotFound()
        return row

    def write(self, event, field_revisions, author_id=None):
        """Saves an event over the one it replaces, and when it happens."""
        self.save(event, field_revisions, author_id)
        self.write_instances(event)

    def save(self, event, field_revisions, author_id=None):
        """Saves an event over the one it replaces. Call write_instances() after
        the last one of a series.

        author_id is the person whose words are new in it. None means that they
        may be anybody's."""
        is_new = self.database.row("SELECT 1 FROM events WHERE id = ?", (event.id,)) is None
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
            "rrule": event.rrule,
            "exdates": json.dumps(event.exdates),
            "rdates": json.dumps(event.rdates),
            "series_id": event.series_id,
            "recurrence_id": event.recurrence_id,
            "data": self.database.seal_json(words, _data_place(event.id)),
        }
        columns = ", ".join(values)
        places = ", ".join(":" + name for name in values)
        # Not INSERT OR REPLACE: that deletes the row first, and with it the
        # changed occurrences of a series.
        updates = ", ".join(f"{name} = excluded.{name}" for name in values)
        self.database.execute(
            f"INSERT INTO events ({columns}) VALUES ({places}) ON CONFLICT (id) DO UPDATE SET {updates}",
            values)
        if not is_new:
            self.authors.forget_others(event.id, author_id)
        elif author_id is not None:
            self.authors.start(event.id, author_id)
        self.words.write(event)
        link_files(self.database, event)

    def read(self, row):
        """Turns a row of the events table into an Event."""
        words = self.database.open_json(row["data"], _data_place(row["id"]))
        words["attachments"] = tuple(words.get("attachments", ()))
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
            rrule=row["rrule"],
            exdates=tuple(json.loads(row["exdates"])),
            rdates=tuple(json.loads(row["rdates"])),
            series_id=row["series_id"],
            recurrence_id=row["recurrence_id"],
            **words)


def require_unchanged(row, event, changed_event, base_revision):
    """Raises ChangedElsewhere when someone changed one of the same fields after
    base_revision. row holds the event as it is saved."""
    field_revisions = json.loads(row["field_revisions"])
    for field in _list_compared_fields(list_changed_fields(event, changed_event)):
        if field_revisions.get(field, 1) > base_revision:
            raise ChangedElsewhere(event)


def list_changed_fields(event, changed_event):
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
