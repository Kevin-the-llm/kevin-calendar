"""Saves the events that another calendar app sends over CalDAV."""

import dataclasses
import json

from ..birthdays import BIRTHDAY, fits_birthday
from ..ical.alarms import MARK
from ..ical.colours import OWN_COLOUR_PROPERTY, read_colour
from ..ical.files import find_uid, read_calendar
from ..ical.guests import without_people
from ..ical.parts import NotACalendar
from ..ical.reader import KIND_PROPERTY, VIDEO_PROPERTIES, CannotRead, EventReader
from ..repeats import is_by_rule
from .importer import ImportTarget, find_main, make_uid, read_group


class CannotStore(Exception):
    """The app's file can't become an event. condition is the name that CalDAV has
    for the reason."""

    def __init__(self, condition):
        super().__init__(condition)
        self.condition = condition


class ChangedSince(Exception):
    """The event is not as the app believes."""


class DavWriter:
    """Writes events through the Importer, which knows the files of other apps.

    Every method takes the person who asks."""

    def __init__(self, database, calendars, events, importer, dav_objects):
        self.database = database
        self.calendars = calendars
        self.events = events
        self.importer = importer
        self.dav_objects = dav_objects

    def put(self, user_id, calendar_id, name, content, is_expected):
        """Makes the event called name, or changes it to what content says. Returns
        whether it is new.

        is_expected takes the DavObject as it is now, or None, and says whether the
        app knows it like that. Raises ChangedSince or CannotStore."""
        found_calendar = _read_one_event(content)
        with self.database.transaction():
            self.calendars.require_writable(user_id, calendar_id)
            dav_object = self.dav_objects.find(user_id, calendar_id, name)
            if not is_expected(dav_object):
                raise ChangedSince()
            main_block, _occurrence_blocks = find_main(found_calendar.groups[0])
            old_row = self._find_old_row(user_id, calendar_id, dav_object, make_uid(main_block))
            event_id = self._write(user_id, calendar_id, old_row, found_calendar)
            if dav_object is None:
                self.dav_objects.set_name(event_id, calendar_id, name)
        return dav_object is None

    def delete(self, user_id, calendar_id, name, is_expected):
        """Deletes the event called name. Returns whether there was one."""
        with self.database.transaction():
            dav_object = self.dav_objects.find(user_id, calendar_id, name)
            if dav_object is None:
                return False
            if not is_expected(dav_object):
                raise ChangedSince()
            self.events.delete(user_id, dav_object.event_id)
        return True

    def _find_old_row(self, user_id, calendar_id, dav_object, uid):
        """Returns the row of the event that is written over, or None.

        An app that undoes a delete sends the event again. That brings back the one
        in the store, with what other people set on it."""
        same_uid_row, _content_key = self.events.origins.find_event(calendar_id, uid) or (None, None)
        if dav_object is None and same_uid_row is not None and same_uid_row["deleted_at"] is not None:
            return same_uid_row
        if same_uid_row is not None and same_uid_row["deleted_at"] is None:
            if dav_object is None or same_uid_row["id"] != dav_object.event_id:
                raise CannotStore("no-uid-conflict")
        if dav_object is None:
            return None
        return self.events.find_row(user_id, dav_object.event_id)

    def _write(self, user_id, calendar_id, old_row, found_calendar):
        """Saves the event of a file over the one in old_row. Returns its id."""
        calendar = self.calendars.get(user_id, calendar_id)
        reader = EventReader(found_calendar.make_zone_finder(calendar.time_zone))
        main_block, occurrence_blocks = find_main(found_calendar.groups[0])
        try:
            group = read_group(reader, main_block, occurrence_blocks, keeps_cancelled=True)
        except CannotRead:
            raise CannotStore("valid-calendar-data") from None
        old_events = {}
        if old_row is not None:
            old_events = self._list_old_events(user_id, old_row)
            self._make_room(old_row, old_events[None], group)
        _keep_unsaid(group, old_events)
        _settle_reminders(group, calendar)
        target = ImportTarget(calendar_id, reader, is_subscription=False)
        self.importer.write_group(user_id, target, old_row, group)
        # The same file can still come in again by an import, as after a change in this app.
        content_key = self.events.origins.find_content_key(group.event_id)
        extra = self._without_known_guests(group)
        self.events.origins.write(
            group.event_id, make_uid(main_block), content_key, extra, exported_uid=find_uid(main_block))
        self.events.guests.note_import(user_id, group.event_id, extra)
        # The importer doesn't when only the details changed that this app doesn't show.
        self.events.instances.write(group.event_id)
        return group.event_id

    def _without_known_guests(self, group):
        """Returns the other lines of the event. Kevin calendar sends the invitations
        of an event that is organized here, so its own list of guests counts."""
        invitation = self.events.guests.find_invitation(group.event_id)
        if invitation is not None and invitation.organizer_id is not None:
            return without_people(group.main.extra)
        return group.main.extra

    def _list_old_events(self, user_id, old_row):
        """Returns {recurrence id: event} for a series, which itself is under None.

        Raises NotAllowed when the person sees one of them only as "Busy": what
        their app sends would replace its words with that."""
        rows = [old_row, *self.database.rows("SELECT * FROM events WHERE series_id = ?", (old_row["id"],))]
        old_events = {}
        for row in rows:
            event = self.events.read(row)
            self.events.require_changeable(user_id, event)
            old_events[event.recurrence_id] = event
        return old_events

    def _make_room(self, old_row, old_series, group):
        """Brings back a deleted event, and removes the changed occurrences that the
        app took back to how the series has them."""
        event_id = old_row["id"]
        self.database.execute("UPDATE events SET deleted_at = NULL WHERE id = ?", (event_id,))
        sent_recurrence_ids = [occurrence.recurrence_id for occurrence in group.occurrences]
        # Its place is taken by the one that the app sends.
        self.database.execute(
            "DELETE FROM events WHERE series_id = ? AND deleted_at IS NOT NULL "
            "AND recurrence_id IN (SELECT value FROM json_each(?))",
            (event_id, json.dumps(sent_recurrence_ids)))
        occurrence_rows = self.database.rows("SELECT * FROM events WHERE series_id = ?", (event_id,))
        exdates = set(group.main.event.exdates)
        kept_recurrence_ids = []
        for row in occurrence_rows:
            recurrence_id = row["recurrence_id"]
            # No app was told of one that the series doesn't have now. An undo can bring it back.
            if recurrence_id in exdates or not is_by_rule(old_series, recurrence_id):
                kept_recurrence_ids.append(recurrence_id)
        self.events.remove_other_occurrences(event_id, sent_recurrence_ids + kept_recurrence_ids)
        self._note_deleted_days(old_series, exdates)
        for row in occurrence_rows:
            if row["deleted_at"] is not None:
                # Its own row says that it is deleted. Here too, it couldn't be restored.
                exdates.discard(row["recurrence_id"])
        group.main.event = dataclasses.replace(group.main.event, exdates=tuple(sorted(exdates)))

    def _note_deleted_days(self, old_series, exdates):
        """Puts the days in the trash that the app deleted from a series, and takes
        those out that it brought back."""
        for recurrence_id in exdates - set(old_series.exdates):
            if self._has_deleted_row(old_series.id, recurrence_id):
                continue
            # An app that moves a series moves its deleted days too. Those are not new.
            if is_by_rule(old_series, recurrence_id):
                self.events.deleted_occurrences.add(old_series.id, recurrence_id)
        for recurrence_id in set(old_series.exdates) - exdates:
            self.events.deleted_occurrences.remove(old_series.id, recurrence_id)

    def _has_deleted_row(self, series_id, recurrence_id):
        """Returns whether a changed occurrence was deleted by itself."""
        row = self.database.row(
            "SELECT 1 FROM events WHERE series_id = ? AND recurrence_id = ? AND deleted_at IS NOT NULL",
            (series_id, recurrence_id))
        return row is not None


def _read_one_event(content):
    """Returns the FoundCalendar in a file, which must have one event with a UID."""
    try:
        found_calendar = read_calendar(content)
    except NotACalendar:
        raise CannotStore("valid-calendar-data") from None
    if not found_calendar.groups:
        raise CannotStore("supported-calendar-component")
    if len(found_calendar.groups) > 1 or find_uid(found_calendar.groups[0][0]) is None:
        raise CannotStore("valid-calendar-object-resource")
    return found_calendar


def _keep_unsaid(group, old_events):
    """Keeps an event private, its colour and its video call when the app's file
    doesn't mention them: some apps drop what they don't know, and others could
    read a private event then. A birthday stays one too."""
    for read_event in (group.main, *group.occurrences):
        old_event = old_events.get(read_event.recurrence_id) or old_events.get(None)
        if old_event is None:
            continue
        # A day that the app changes by itself gets the files of its series.
        kept_fields = {"attachments": old_event.attachments}
        if "CLASS" not in read_event.names:
            kept_fields["visibility"] = old_event.visibility
        if "COLOR" not in read_event.names or _lost_its_mix(read_event, old_event):
            kept_fields["colour"] = old_event.colour
        if VIDEO_PROPERTIES.isdisjoint(read_event.names):
            kept_fields["video_link"] = old_event.video_link
        read_event.event = dataclasses.replace(read_event.event, **kept_fields)
    old_main = old_events.get(None)
    if old_main is not None and old_main.kind == BIRTHDAY and KIND_PROPERTY not in group.main.names:
        birthday = dataclasses.replace(group.main.event, kind=BIRTHDAY, birth_year=old_main.birth_year)
        # The app can have given it a clock time, or another rule.
        if fits_birthday(birthday):
            group.main.event = birthday


def _lost_its_mix(read_event, old_event):
    """Tells if the app's file has only the closest word for a mixed colour."""
    if old_event.colour is None or OWN_COLOUR_PROPERTY in read_event.names:
        return False
    return read_event.event.colour == read_colour(old_event.colour)


def _settle_reminders(group, calendar):
    """Makes the reminders None where they are what the event has anyway, so that it
    still follows its calendar or its series."""
    for read_event in (group.main, *group.occurrences):
        if read_event.reminders is None and MARK not in read_event.names:
            # No alarm in an app means that the person wants none.
            read_event.reminders = []
    usual_reminders = calendar.reminders_all_day if group.main.event.all_day else calendar.reminders
    if group.main.reminders == sorted(usual_reminders):
        group.main.reminders = None
    for occurrence in group.occurrences:
        inherited_reminders = group.main.reminders
        if inherited_reminders is None:
            inherited_reminders = calendar.reminders_all_day if occurrence.event.all_day else calendar.reminders
        if occurrence.reminders == sorted(inherited_reminders):
            occurrence.reminders = None
