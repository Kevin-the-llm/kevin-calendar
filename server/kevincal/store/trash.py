"""The trash: deleted events, until they are gone for good after 30 days.

A deleted event keeps its row. One deleted occurrence of a series is only an
exdate there, so the table deleted_occurrences says when it was deleted.
"""

import datetime
import json
import time

from ..access import ROLES_THAT_WRITE, sees_details
from ..repeats import is_by_rule, occurrence_of
from ..times import format_utc, when_it_happens
from .calendars import NotFound
from .instances import MY_ANSWER, make_instance

DAYS_KEPT = 30
SECONDS_KEPT = DAYS_KEPT * 24 * 60 * 60

# An import can be deleted event by event, and nobody reads further than this.
MOST_LISTED = 500


class DeletedOccurrenceStore:
    """Reads and writes the deleted_occurrences table."""

    def __init__(self, database, clock=time.time):
        self.database = database
        self.clock = clock

    def add(self, series_id, recurrence_id):
        """Notes that an occurrence was deleted now."""
        self._write(series_id, recurrence_id, int(self.clock()))

    def remove(self, series_id, recurrence_id):
        """Forgets an occurrence, because it is back or gone for good."""
        self.database.execute(
            "DELETE FROM deleted_occurrences WHERE event_id = ? AND recurrence_id = ?",
            (series_id, recurrence_id))

    def move(self, old_series_id, new_series_id, rename, first=""):
        """Lets the deleted occurrences follow a change to their series, from the
        occurrence first on. rename turns an old recurrence id into the new one."""
        rows = self.database.rows(
            "SELECT * FROM deleted_occurrences WHERE event_id = ? AND recurrence_id >= ?",
            (old_series_id, first))
        # All go before any comes back: a new name can be the old one of another.
        for row in rows:
            self.remove(old_series_id, row["recurrence_id"])
        for row in rows:
            self._write(new_series_id, rename(row["recurrence_id"]), row["deleted_at"])

    def _write(self, series_id, recurrence_id, deleted_at):
        """Saves one row."""
        self.database.execute(
            "INSERT OR REPLACE INTO deleted_occurrences (event_id, recurrence_id, deleted_at) VALUES (?, ?, ?)",
            (series_id, recurrence_id, deleted_at))


class TrashStore:
    """Lists what was deleted, and removes it for good.

    Every method but purge_old() takes the person who asks. They only find what
    they may also restore."""

    def __init__(self, database, events, clock=time.time):
        self.database = database
        self.events = events
        self.clock = clock

    def list(self, user_id):
        """Returns the TrashItems of the API, the last deleted first."""
        items = []
        for row, recurrence_id in self._find(user_id)[:MOST_LISTED]:
            items.append(self._make_item(row, recurrence_id))
        return items

    def remove(self, user_id, event_id, recurrence_id):
        """Removes one event for good, or one occurrence of a series."""
        with self.database.transaction():
            for row, found_recurrence_id in self._find(user_id):
                if (row["id"], found_recurrence_id) == (event_id, recurrence_id):
                    self._remove_for_good(row, recurrence_id)
                    return
        raise NotFound()

    def empty(self, user_id):
        """Removes everything for good that the person finds in the trash."""
        with self.database.transaction():
            for row, recurrence_id in self._find(user_id):
                self._remove_for_good(row, recurrence_id)

    def purge_old(self):
        """Removes what was deleted more than 30 days ago. Returns how many."""
        oldest = self._oldest()
        with self.database.transaction():
            rows = self.database.rows("SELECT * FROM events WHERE deleted_at < ?", (oldest,))
            for row in rows:
                self._remove_for_good(row, None)
            self.database.execute("DELETE FROM deleted_occurrences WHERE deleted_at < ?", (oldest,))
        return len(rows)

    def _oldest(self):
        """Returns since when something has to be deleted to still be here."""
        return int(self.clock()) - SECONDS_KEPT

    def _find(self, user_id):
        """Returns (events row, recurrence id) for all that the person can restore.

        The recurrence id is None for an event that was deleted whole."""
        found = []
        for row in self._list_deleted_rows(user_id):
            event = self.events.read(row)
            if not sees_details(row["role"], event):
                continue
            recurrence_id = row["deleted_recurrence_id"]
            if self._would_come_back(event, recurrence_id):
                found.append((row, recurrence_id))
        return found

    def _list_deleted_rows(self, user_id):
        """Returns the deleted events and the series with deleted occurrences, in
        the calendars that the person may change."""
        return self.database.rows(
            "WITH deleted AS ("
            "  SELECT id AS event_id, NULL AS deleted_recurrence_id, deleted_at AS moment "
            "  FROM events WHERE deleted_at IS NOT NULL "
            "  UNION ALL "
            "  SELECT event_id, deleted_occurrences.recurrence_id, deleted_occurrences.deleted_at "
            "  FROM deleted_occurrences "
            "  JOIN events ON events.id = event_id WHERE events.deleted_at IS NULL) "
            f"SELECT events.*, {MY_ANSWER}, role, deleted_recurrence_id, moment FROM deleted "
            "JOIN events ON events.id = event_id "
            "JOIN calendars ON calendars.id = events.calendar_id "
            "JOIN calendar_users ON calendar_users.calendar_id = events.calendar_id "
            "WHERE user_id = :user_id AND kind != 'subscription' AND moment >= :oldest "
            "AND role IN (SELECT value FROM json_each(:roles)) "
            "ORDER BY moment DESC, events.id, deleted_recurrence_id",
            {"user_id": user_id, "oldest": self._oldest(), "roles": json.dumps(ROLES_THAT_WRITE)})

    def _would_come_back(self, event, recurrence_id):
        """Returns whether the person would see it again after a restore. Not when
        its series was deleted too, or no longer has that occurrence."""
        if recurrence_id is not None:
            return recurrence_id in event.exdates and is_by_rule(event, recurrence_id)
        if event.series_id is None:
            return True
        series_row = self._find_series_row(event)
        if series_row["deleted_at"] is not None:
            return False
        series = self.events.read(series_row)
        return series.rrule is not None and is_by_rule(series, event.recurrence_id)

    def _make_item(self, row, recurrence_id):
        """Returns a TrashItem of the API."""
        event = self.events.read(row)
        if recurrence_id is not None:
            event = occurrence_of(event, recurrence_id)
        starts, ends = when_it_happens(event)
        instance = make_instance(event, row, starts, ends, recurrence_id or event.recurrence_id)
        instance["reminders"] = None
        deleted_at = datetime.datetime.fromtimestamp(row["moment"], datetime.UTC)
        return {"deleted_at": format_utc(deleted_at), "instance": instance}

    def _remove_for_good(self, row, recurrence_id):
        """Removes an event, or forgets that an occurrence can come back."""
        if recurrence_id is not None:
            self.events.deleted_occurrences.remove(row["id"], recurrence_id)
            return
        event = self.events.read(row)
        if event.series_id is not None:
            self._keep_away(event)
        self.database.execute("DELETE FROM events WHERE id = ?", (event.id,))

    def _keep_away(self, occurrence):
        """Makes a changed occurrence a deleted one in its series. Otherwise the
        original would show up again once its own event is gone."""
        series_row = self._find_series_row(occurrence)
        if series_row is None:
            return
        exdates = json.loads(series_row["exdates"])
        if occurrence.recurrence_id not in exdates:
            exdates.append(occurrence.recurrence_id)
        self.database.execute(
            "UPDATE events SET exdates = ? WHERE id = ?", (json.dumps(exdates), occurrence.series_id))

    def _find_series_row(self, occurrence):
        """Returns the row of a changed occurrence's series, or None."""
        return self.database.row("SELECT * FROM events WHERE id = ?", (occurrence.series_id,))
