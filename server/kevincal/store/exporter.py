"""Writes a person's calendars into files."""

import dataclasses
import datetime
import json

from ..access import hide_details, sees_details
from ..ical.guests import without_people, write_guest, write_organizer
from ..ical.writer import FileEvent, write_calendar, write_object
from ..repeats import list_by_rule, read_time


# What an event from a file keeps, and its guests may see too.
LINES_FOR_GUESTS = ("RRULE", "RDATE", "EXDATE", "RECURRENCE-ID", "URL", "GEO")


class Exporter:
    """Reads calendars through the stores."""

    def __init__(self, database, calendars, events):
        self.database = database
        self.calendars = calendars
        self.events = events

    def write(self, user_id, calendar_id, with_reminders=True):
        """Returns (calendar, the bytes of its file) as this person sees it."""
        calendar = self.calendars.get(user_id, calendar_id)
        file_events = self._list_events(user_id, calendar)
        if not with_reminders:
            file_events = [dataclasses.replace(it, reminders=None) for it in file_events]
        return calendar, write_calendar(calendar, file_events, datetime.datetime.now(datetime.UTC))

    def write_owned(self, user_id, time_zone):
        """Goes through what write() returns for each calendar the person owns.

        A subscription is not theirs: it can be added again by its address."""
        for calendar in self.calendars.list(user_id, time_zone):
            if calendar.role == "owner" and calendar.kind == "own":
                yield self.write(user_id, calendar.id)

    def write_objects(self, user_id, calendar_id, event_ids):
        """Returns {event id: the bytes of a file with only this event} for those of
        the events that are in the calendar. A series has its changed occurrences."""
        calendar = self.calendars.get(user_id, calendar_id)
        file_events_by_id = {}
        for file_event in self._list_events(user_id, calendar, event_ids):
            event_id = file_event.event.series_id or file_event.event.id
            # To another app, the reminders it gets are simply those of the event.
            file_event = dataclasses.replace(file_event, has_own_reminders=None)
            file_events_by_id.setdefault(event_id, []).append(file_event)
        now = datetime.datetime.now(datetime.UTC)
        objects = {}
        for event_id, file_events in file_events_by_id.items():
            objects[event_id] = write_object(file_events, now)
        return objects

    def _list_events(self, user_id, calendar, event_ids=None):
        """Returns the FileEvents of a calendar, or only of some events in it. Each
        series comes with its changed occurrences."""
        rows = self.database.rows(
            "SELECT * FROM events WHERE calendar_id = :calendar_id AND (:event_ids IS NULL "
            "OR COALESCE(series_id, id) IN (SELECT value FROM json_each(:event_ids))) ORDER BY start_local, id",
            {"calendar_id": calendar.id, "event_ids": None if event_ids is None else json.dumps(event_ids)})
        occurrence_rows = {}
        for row in rows:
            if row["series_id"] is not None:
                occurrence_rows.setdefault(row["series_id"], []).append(row)
        details = _EventDetails(
            calendar, self._list_origins(calendar.id, event_ids),
            self.events.reminders.get_all(user_id, [row["id"] for row in rows]))
        file_events = []
        for row in rows:
            if row["series_id"] is None and row["deleted_at"] is None:
                file_events += self._write_group(details, row, occurrence_rows.get(row["id"], []))
        return file_events

    def list_for_guests(self, event_id, sequence):
        """Returns the FileEvents of an event as its guests get them, still without
        the lines about people."""
        row = self.database.row("SELECT * FROM events WHERE id = ?", (event_id,))
        occurrence_rows = self.database.rows(
            "SELECT * FROM events WHERE series_id = ? ORDER BY recurrence_id", (event_id,))
        uid = self.events.origins.find_uid(event_id)
        origins = {event_id: (uid, self.events.origins.read_extra(event_id))}
        return self._write_group(_GuestDetails(origins, sequence), row, occurrence_rows)

    def _list_origins(self, calendar_id, event_ids):
        """Returns {event id: (UID, extra lines)}, with the guests that the events
        of a calendar got here. event_ids can be None for all of them."""
        origins = self.events.origins.list(calendar_id, event_ids)
        rows = self.database.rows(
            "SELECT id, series_id FROM events JOIN invitations ON event_id = COALESCE(series_id, id) "
            "WHERE calendar_id = :calendar_id AND organizer_id IS NOT NULL AND (:event_ids IS NULL "
            "OR event_id IN (SELECT value FROM json_each(:event_ids)))",
            {"calendar_id": calendar_id, "event_ids": None if event_ids is None else json.dumps(event_ids)})
        for row in rows:
            main_id = row["series_id"] or row["id"]
            uid, extra = origins.get(row["id"], (main_id, []))
            lines = [write_organizer(self.events.guests.find_organizer(main_id))]
            lines += [write_guest(guest) for guest in self.events.guests.list(main_id)]
            origins[row["id"]] = (uid, without_people(extra) + lines)
        return origins

    def _write_group(self, details, row, occurrence_rows):
        """Returns the FileEvents of an event and its changed occurrences."""
        event = self.events.read(row)
        if event.rrule is None or not occurrence_rows:
            return [details.make_file_event(event)]
        last_day = read_time(max(it["recurrence_id"] for it in occurrence_rows)).date()
        recurrence_ids = set(list_by_rule(event, last_day))
        changed_occurrences = []
        exdates = set(event.exdates)
        for occurrence_row in occurrence_rows:
            occurrence = self.events.read(occurrence_row)
            if occurrence_row["deleted_at"] is not None:
                exdates.add(occurrence.recurrence_id)
            # One that the series no longer has is kept for an undo, and not shown.
            elif occurrence.recurrence_id in recurrence_ids - exdates:
                changed_occurrences.append(details.make_file_event(occurrence, series=event))
        event = dataclasses.replace(event, exdates=tuple(sorted(exdates)))
        return [details.make_file_event(event), *changed_occurrences]


class _EventDetails:
    """What a file says about the events of a calendar, beside the events."""

    def __init__(self, calendar, origins, own_reminders):
        self.calendar = calendar
        self.origins = origins
        self.own_reminders = own_reminders

    def make_file_event(self, event, series=None):
        """Returns the FileEvent. series is what a changed occurrence belongs to."""
        uid, _extra = self.origins.get(event.series_id or event.id, (event.series_id or event.id, []))
        _uid, extra = self.origins.get(event.id, (None, []))
        if not sees_details(self.calendar.role, event):
            event = hide_details(self.calendar.role, event)
            extra = []
        reminders = self.own_reminders.find(event.id, event.series_id)
        has_own_reminders = reminders is not None
        if reminders is None:
            reminders = self.calendar.reminders_all_day if event.all_day else self.calendar.reminders
        return FileEvent(event, uid, reminders, has_own_reminders, extra, series)


class _GuestDetails:
    """What an invitation says about the events, beside the events."""

    def __init__(self, origins, sequence):
        self.origins = origins
        self.sequence = sequence

    def make_file_event(self, event, series=None):
        """Returns the FileEvent. Colours and reminders are the person's own."""
        uid, _extra = self.origins[event.series_id or event.id]
        _uid, extra = self.origins.get(event.id, (None, []))
        kept_lines = [line for line in extra if line.upper().startswith(LINES_FOR_GUESTS)]
        return FileEvent(
            dataclasses.replace(event, colour=None), uid, None, False, kept_lines, series, self.sequence)
