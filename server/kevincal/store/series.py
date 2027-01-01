"""Changes to a repeating event: one occurrence, that and the following, or all.

A change is always written about one occurrence, the one the person had in front
of them. A changed occurrence becomes an event of its own that names its series.
It is kept when the series no longer has that occurrence, but not shown, so that
undoing the change to the series brings it back too.
"""

import dataclasses
import uuid

from ..birthdays import BIRTHDAY
from ..repeats import (
    count_before,
    end_before,
    has_same_count,
    is_by_rule,
    occurrence_of,
    read_time,
    without_first,
    write_time,
)
from .calendars import NotFound
from .events import (
    ChangedElsewhere,
    DeletedElsewhere,
    WholeSeriesOnly,
    list_changed_fields,
    require_unchanged,
)

SCOPES = ("this", "following", "all")


class SeriesStore:
    """Changes series and their occurrences, through the EventStore.

    recurrence_id names the occurrence. Every method takes the person who asks."""

    def __init__(self, database, events):
        self.database = database
        self.events = events

    def get_occurrence(self, user_id, series_id, recurrence_id):
        """Returns the series with the start and end of one occurrence."""
        series = self.events.get(user_id, series_id)
        _require_occurrence(series, recurrence_id)
        return occurrence_of(series, recurrence_id)

    def change(self, user_id, series_id, base_revision, make_changed, scope, recurrence_id, own_changes):
        """Changes what scope says. Returns the event that the change is in.

        recurrence_id can be None for all, and for an event that doesn't repeat.
        own_changes holds "reminders" when the person changed theirs."""
        has_own_changes = bool(own_changes)
        with self.database.transaction():
            event = self._change_event(
                user_id, series_id, base_revision, make_changed, scope, recurrence_id, has_own_changes)
            if has_own_changes:
                self.events.reminders.set(user_id, event.id, own_changes["reminders"])
        return event

    def _change_event(
            self, user_id, series_id, base_revision, make_changed, scope, recurrence_id, needs_own_event):
        """Changes what everyone sees. With needs_own_event, scope gets an event
        of its own even when nothing about it changes."""
        with self.database.transaction():
            row = self.events.find_row(user_id, series_id)
            series = self.events.read(row)
            if row["deleted_at"] is not None:
                raise DeletedElsewhere(series)
            if series.rrule is None and recurrence_id is None:
                return self.events.change(user_id, series_id, base_revision, make_changed)
            if series.kind == BIRTHDAY and scope != "all":
                raise WholeSeriesOnly()
            if recurrence_id is None:
                recurrence_id = series.start
            _require_occurrence(series, recurrence_id)
            changed = make_changed(occurrence_of(series, recurrence_id))
            if scope == "this":
                return self._change_this(user_id, row, recurrence_id, changed, base_revision, needs_own_event)
            if scope == "following" and recurrence_id != series.start:
                return self._change_following(
                    user_id, row, recurrence_id, changed, base_revision, needs_own_event)
            return self._change_all(user_id, row, recurrence_id, changed, base_revision)

    def _change_this(self, user_id, series_row, recurrence_id, changed, base_revision, needs_own_event):
        """Makes an event for one occurrence."""
        series = self.events.read(series_row)
        occurrence = occurrence_of(series, recurrence_id)
        if changed.calendar_id != series.calendar_id or changed.rrule != series.rrule:
            raise WholeSeriesOnly()
        if recurrence_id in series.exdates:
            raise DeletedElsewhere(occurrence)
        self._require_not_changed_by_itself(user_id, series.id, recurrence_id)
        require_unchanged(series_row, occurrence, changed, base_revision)
        if changed == occurrence and not needs_own_event:
            return occurrence
        self.events.require_changeable(user_id, series)
        changed_occurrence = dataclasses.replace(
            changed, id=str(uuid.uuid4()), revision=1, rrule=None, exdates=(), rdates=(),
            series_id=series.id, recurrence_id=recurrence_id)
        self.events.write(changed_occurrence, field_revisions={}, author_id=self._find_author(user_id, series))
        return changed_occurrence

    def _require_not_changed_by_itself(self, user_id, series_id, recurrence_id):
        """Raises when the occurrence already is an event of its own."""
        row = self.database.row(
            "SELECT id FROM events WHERE series_id = ? AND recurrence_id = ?", (series_id, recurrence_id))
        if row is None:
            return
        row = self.events.find_row(user_id, row["id"])
        event = self.events.read(row)
        if row["deleted_at"] is not None:
            raise DeletedElsewhere(event)
        raise ChangedElsewhere(event)

    def _change_following(
            self, user_id, series_row, recurrence_id, changed, base_revision, needs_own_event):
        """Ends the series before an occurrence and starts a new one there."""
        series = self.events.read(series_row)
        if changed == occurrence_of(series, recurrence_id) and not needs_own_event:
            return series
        if series.revision > base_revision:
            raise ChangedElsewhere(series)
        self.events.require_changeable(user_id, series)
        self.events.calendars.require_writable(user_id, changed.calendar_id)
        rule = changed.rrule
        # "10 times" is about the whole series, also when it moves to another weekday.
        if has_same_count(rule, series.rrule):
            rule = without_first(rule, count_before(series, recurrence_id))
        later_exdates = [exdate for exdate in series.exdates if exdate >= recurrence_id]
        later_rdates = [rdate for rdate in series.rdates if rdate > recurrence_id]
        shift = read_time(changed.start) - read_time(recurrence_id)
        new_series = dataclasses.replace(
            changed, id=str(uuid.uuid4()), revision=1, rrule=rule,
            exdates=_shift_all(later_exdates, shift, changed.all_day),
            rdates=_shift_all(later_rdates, shift, changed.all_day))
        author_id = self._find_author(user_id, series)
        self._end_series(user_id, series_row, recurrence_id)
        self.events.write(new_series, field_revisions={}, author_id=author_id)
        self.events.reminders.copy(series.id, new_series.id)
        self.events.origins.copy_extra(series.id, new_series.id)
        self.events.guests.copy(series.id, new_series.id)
        self._change_occurrences(user_id, series, new_series, shift, first=recurrence_id)
        return new_series

    def _change_all(self, user_id, series_row, recurrence_id, changed, base_revision):
        """Changes the series, by as much as the occurrence was changed."""
        series = self.events.read(series_row)
        shift = read_time(changed.start) - read_time(recurrence_id)
        length = read_time(changed.end) - read_time(changed.start)
        start = read_time(series.start) + shift
        changed_series = dataclasses.replace(
            changed,
            start=write_time(start, changed.all_day),
            end=write_time(start + length, changed.all_day),
            exdates=_shift_all(series.exdates, shift, changed.all_day),
            rdates=_shift_all(series.rdates, shift, changed.all_day))
        if changed_series == series:
            return series
        if series.revision > base_revision:
            raise ChangedElsewhere(series)
        changed_series = self.events.replace(user_id, series_row, changed_series)
        self._change_occurrences(user_id, series, changed_series, shift)
        return changed_series

    def _change_occurrences(self, user_id, old_series, new_series, shift, first=""):
        """Lets the occurrences that were changed by themselves follow a change to
        their series, from the occurrence first on. So do the deleted ones.

        A field that they had in common with the series still is in common."""
        def rename(recurrence_id):
            return write_time(read_time(recurrence_id) + shift, new_series.all_day)

        self.events.deleted_occurrences.move(old_series.id, new_series.id, rename, first)
        rows = self.database.rows(
            "SELECT * FROM events WHERE series_id = ? AND recurrence_id >= ?", (old_series.id, first))
        for row in rows:
            event = self.events.read(row)
            if new_series.calendar_id != old_series.calendar_id:
                # In a calendar of their own, a private one would lose its secret.
                self.events.require_changeable(user_id, event)
            old_occurrence = occurrence_of(old_series, event.recurrence_id)
            new_recurrence_id = rename(event.recurrence_id)
            new_occurrence = occurrence_of(new_series, new_recurrence_id)
            own_fields = {}
            for field in list_changed_fields(old_occurrence, event):
                own_fields[field] = getattr(event, field)
            has_own_time = "start" in own_fields or "end" in own_fields or "all_day" in own_fields
            if has_own_time:
                for field in ("all_day", "start", "end", "time_zone", "end_time_zone"):
                    own_fields[field] = getattr(event, field)
            own_fields.update(
                rrule=None, exdates=(), rdates=(), calendar_id=new_series.calendar_id,
                series_id=new_series.id, recurrence_id=new_recurrence_id, revision=event.revision + 1)
            self.events.write(
                dataclasses.replace(new_occurrence, **own_fields), field_revisions={},
                author_id=self._find_author(user_id, new_series))

    def delete(self, user_id, series_id, scope, recurrence_id):
        """Deletes what scope says."""
        with self.database.transaction():
            row = self.events.find_row(user_id, series_id)
            series = self.events.read(row)
            if recurrence_id is not None:
                _require_occurrence(series, recurrence_id)
            if scope == "all" or (scope == "following" and recurrence_id == series.start):
                self.events.delete(user_id, series_id)
            elif scope == "following":
                self._end_series(user_id, row, recurrence_id)
            elif recurrence_id not in series.exdates:
                exdates = (*series.exdates, recurrence_id)
                self.events.replace(user_id, row, dataclasses.replace(series, exdates=exdates))
                self.events.deleted_occurrences.add(series_id, recurrence_id)

    def restore_occurrence(self, user_id, series_id, recurrence_id):
        """Brings back one deleted occurrence. Returns the series."""
        with self.database.transaction():
            row = self.events.find_row(user_id, series_id)
            series = self.events.read(row)
            _require_occurrence(series, recurrence_id)
            exdates = tuple(exdate for exdate in series.exdates if exdate != recurrence_id)
            restored_series = self.events.replace(user_id, row, dataclasses.replace(series, exdates=exdates))
            self.events.deleted_occurrences.remove(series_id, recurrence_id)
            return restored_series

    def _find_author(self, user_id, series):
        """Returns the person if they wrote all of a series, else None: an event
        that is made from it has the words of the series."""
        return user_id if self.events.authors.is_only_author(user_id, series.id) else None

    def _end_series(self, user_id, series_row, recurrence_id):
        """Ends a series before an occurrence."""
        series = self.events.read(series_row)
        rule = end_before(series, recurrence_id)
        rdates = tuple(rdate for rdate in series.rdates if rdate < recurrence_id)
        ended_series = dataclasses.replace(series, rrule=rule, rdates=rdates)
        self.events.replace(user_id, series_row, ended_series)


def _require_occurrence(series, recurrence_id):
    """Raises NotFound unless the event repeats and has this occurrence."""
    if series.rrule is None or not is_by_rule(series, recurrence_id):
        raise NotFound()


def _shift_all(recurrence_ids, shift, all_day):
    """Moves the names of occurrences along with their series."""
    return tuple(write_time(read_time(name) + shift, all_day) for name in recurrence_ids)
