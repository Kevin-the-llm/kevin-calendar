"""Brings the events of a file into a person's calendars."""

import dataclasses
import datetime
import time
import uuid

from ..access import sees_details
from ..ical.files import find_uid
from ..ical.parts import first_by_name, read_lines
from ..ical.reader import CannotRead, EventReader, ReadEvent
from ..repeats import list_by_rule, read_time

# A proxy gives up on an answer after a minute, so a large file takes more calls.
SECONDS_PER_CALL = 20

MOST_NOTES = 200


@dataclasses.dataclass
class ImportReport:
    """What one call did, as in the API. An event with its changed occurrences
    counts as one."""

    done: int
    total: int
    added: int = 0
    updated: int = 0
    unchanged: int = 0
    skipped: int = 0
    notes: list = dataclasses.field(default_factory=list)

    def add_note(self, title, day, text, skipped=False):
        """Adds a note, unless there are too many."""
        if len(self.notes) < MOST_NOTES:
            self.notes.append({"title": title, "day": day, "skipped": skipped, "text": text})


@dataclasses.dataclass(frozen=True)
class ImportTarget:
    """The calendar that events go to, and what reads their times."""

    calendar_id: str
    reader: EventReader
    is_subscription: bool


class Importer:
    """Writes the events of FoundCalendars, through the EventStore."""

    def __init__(self, database, calendars, events, clock=time.monotonic):
        self.database = database
        self.calendars = calendars
        self.events = events
        self.clock = clock

    def run(self, user_id, targets, start_at):
        """Imports for some seconds and returns an ImportReport.

        targets holds (FoundCalendar, calendar id). start_at is how many events
        earlier calls have done."""
        for _found_calendar, calendar_id in targets:
            self.calendars.require_writable(user_id, calendar_id)
        report, _event_ids = self._run(user_id, targets, start_at, SECONDS_PER_CALL, is_subscription=False)
        return report

    def replace(self, user_id, calendar_id, found_calendar, seconds):
        """Makes a subscription the same as the file that it comes from.

        Returns whether it got to the end in so many seconds. If not, the next try
        is quick about the events that are there already."""
        report, event_ids = self._run(
            user_id, [(found_calendar, calendar_id)], 0, seconds, is_subscription=True)
        if report.done < report.total:
            return False
        rows = self.database.rows(
            "SELECT id FROM events WHERE calendar_id = ? AND series_id IS NULL", (calendar_id,))
        for row in rows:
            if row["id"] not in event_ids:
                self.events.remove(row["id"])
        return True

    def save_invitation(self, user_id, calendar_id, blocks, zone_finder):
        """Writes the event of an invitation over the one that is there. Returns
        its id. Raises CannotRead."""
        report = ImportReport(done=0, total=1)
        # Its alarms are its sender's, as in a subscription.
        target = ImportTarget(calendar_id, EventReader(zone_finder), is_subscription=True)
        event_id = self._import_group(user_id, target, blocks, report)
        if event_id is None:
            raise CannotRead(report.notes[-1]["text"])
        return event_id

    def save_invited_occurrence(self, series_row, block, zone_finder, is_cancelled):
        """Writes one occurrence of a series that is there. Raises CannotRead."""
        series = self.events.read(series_row)
        occurrence = EventReader(zone_finder).read(block, series=series)
        row = self.database.row(
            "SELECT * FROM events WHERE series_id = ? AND recurrence_id = ?",
            (series.id, occurrence.recurrence_id))
        event = dataclasses.replace(
            occurrence.event, id=row["id"] if row else str(uuid.uuid4()), calendar_id=series.calendar_id,
            series_id=series.id, recurrence_id=occurrence.recurrence_id)
        if is_cancelled:
            event = dataclasses.replace(event, status="cancelled", busy=False)
        if self._save(row, event):
            self.events.write_instances(series)
        # Without it, the next whole invitation would look like the last one.
        self.events.origins.forget_content(series.id)

    def _run(self, user_id, targets, start_at, seconds, is_subscription):
        """Imports for so many seconds. Returns an ImportReport and the ids of the
        events that are both in the file and in the calendar now."""
        stop_at = self.clock() + seconds
        steps = []
        for found_calendar, calendar_id in targets:
            calendar = self.calendars.get(user_id, calendar_id)
            reader = EventReader(found_calendar.make_zone_finder(calendar.time_zone))
            target = ImportTarget(calendar_id, reader, is_subscription)
            for blocks in found_calendar.groups:
                steps.append((target, blocks))
        report = ImportReport(done=min(start_at, len(steps)), total=len(steps))
        event_ids = set()
        for target, blocks in steps[start_at:]:
            event_ids.add(self._import_group(user_id, target, blocks, report))
            report.done += 1
            if self.clock() > stop_at:
                break
        return report, event_ids

    def _import_group(self, user_id, target, blocks, report):
        """Imports an event with its changed occurrences, or notes why not.

        Returns its id, or None."""
        main_block, occurrence_blocks = find_main(blocks)
        uid = make_uid(main_block)
        content_key = self.events.origins.make_content_key(_content_of(blocks))
        try:
            with self.database.transaction():
                # The calendar can be gone since the event before this one.
                role = self.calendars.get(user_id, target.calendar_id).role
                old_row, old_content_key = self.events.origins.find_event(target.calendar_id, uid) or (None, None)
                if old_row is not None and old_row["deleted_at"] is not None:
                    raise CannotRead("It was deleted from this calendar.")
                if old_row is not None and not sees_details(role, self.events.read(old_row)):
                    raise CannotRead("Someone made it private in this calendar.")
                if old_content_key == content_key:
                    report.unchanged += 1
                    return old_row["id"]
                group = read_group(target.reader, main_block, occurrence_blocks)
                is_changed = self.write_group(user_id, target, old_row, group)
                self.events.origins.write(
                    group.event_id, uid, content_key, group.main.extra, exported_uid=find_uid(main_block))
                if not target.is_subscription:
                    self.events.guests.note_import(user_id, group.event_id, group.main.extra)
        except CannotRead as problem:
            report.skipped += 1
            title, day = _describe(target.reader, main_block)
            report.add_note(title, day, str(problem), skipped=True)
            return None
        if old_row is None:
            report.added += 1
        elif is_changed:
            report.updated += 1
        else:
            report.unchanged += 1
        for note in group.notes:
            report.add_note(group.main.event.title, group.main.event.start[:10], note)
        return group.event_id

    def write_group(self, user_id, target, old_row, group):
        """Saves the event and its changed occurrences. Returns whether anything
        is different now."""
        group.event_id = old_row["id"] if old_row else str(uuid.uuid4())
        event = dataclasses.replace(group.main.event, id=group.event_id, calendar_id=target.calendar_id)
        is_changed = self._save(old_row, event)
        if target.is_subscription:
            recurrence_ids = [occurrence.recurrence_id for occurrence in group.occurrences]
            is_changed |= self.events.remove_other_occurrences(event.id, recurrence_ids)
        else:
            self._set_reminders(user_id, event.id, group.main.reminders, is_new=old_row is None)
        for occurrence in group.occurrences:
            row = self.database.row(
                "SELECT * FROM events WHERE series_id = ? AND recurrence_id = ?",
                (event.id, occurrence.recurrence_id))
            occurrence_event = dataclasses.replace(
                occurrence.event, id=row["id"] if row else str(uuid.uuid4()), calendar_id=target.calendar_id,
                series_id=event.id, recurrence_id=occurrence.recurrence_id)
            if self._save(row, occurrence_event):
                is_changed = True
            if not target.is_subscription:
                self._set_reminders(user_id, occurrence_event.id, occurrence.reminders, is_new=row is None)
            self.events.origins.write(
                occurrence_event.id, occurrence_event.id, "", occurrence.extra)
        if is_changed:
            self.events.write_instances(event)
        return is_changed

    def _save(self, old_row, event):
        """Saves an event. Returns whether it is new or different."""
        if old_row is None:
            self.events.save(event, field_revisions={})
            return True
        # The file knows nothing about the store's revisions and attachments.
        attachments = self.events.read(old_row).attachments
        next_version = self.events.make_next_version(
            old_row, dataclasses.replace(event, revision=old_row["revision"], attachments=attachments))
        if next_version is None:
            return False
        self.events.save(*next_version)
        return True

    def _set_reminders(self, user_id, event_id, reminders, is_new):
        """Gives the person the reminders of the file. Those of a subscription are
        its publisher's, so they never get here."""
        if reminders is None and is_new:
            return
        self.events.reminders.set(user_id, event_id, reminders)


@dataclasses.dataclass
class _Group:
    """An event of the file, and the occurrences of it that are different."""

    main: ReadEvent
    occurrences: list
    notes: list
    event_id: str = ""


def find_main(blocks):
    """Returns (the series or single event, its changed occurrences).

    A file can have an event twice. The last one counts."""
    main_block = None
    occurrence_blocks = []
    for block in blocks:
        if _starts_a_line(block, "RECURRENCE-ID"):
            occurrence_blocks.append(block)
        else:
            main_block = block
    if main_block is None:
        # An occurrence without its series is an event by itself.
        return occurrence_blocks[-1], []
    return main_block, occurrence_blocks


def _starts_a_line(block, name):
    """Returns whether an event has a property."""
    return any(line[:len(name)].upper() == name for line in block)


def make_uid(main_block):
    """Returns what an event is found by when it comes in again: its UID, or its
    words when it has none."""
    uid = find_uid(main_block)
    if uid is None:
        return "\n".join(_lasting_lines(main_block))
    if _starts_a_line(main_block, "RECURRENCE-ID"):
        occurrence = first_by_name(read_lines(main_block))["RECURRENCE-ID"]
        return f"{uid}\n{occurrence.value}"
    return uid


def _content_of(blocks):
    """Returns all that a file says about an event."""
    lines = []
    for block in blocks:
        lines += _lasting_lines(block)
    return "\n".join(lines)


def _lasting_lines(block):
    """Returns the lines that are the same in the next export of the same event."""
    return [line for line in block if not line.upper().startswith("DTSTAMP")]


def read_group(reader, main_block, occurrence_blocks, keeps_cancelled=False):
    """Returns the _Group of an event. Raises CannotRead.

    With keeps_cancelled, an event that is cancelled is an event like others."""
    main = reader.read(main_block)
    notes = list(main.notes)
    if main.event.status == "cancelled" and not keeps_cancelled:
        raise CannotRead("It was cancelled.")
    if main.event.rrule is None:
        return _Group(main, [], notes)
    occurrences = {}
    exdates = set(main.event.exdates)
    for block in occurrence_blocks:
        try:
            occurrence = reader.read(block, series=main.event)
        except CannotRead as problem:
            notes.append(f"One changed day of it was left out. {problem}")
            continue
        if occurrence.event.status == "cancelled":
            exdates.add(occurrence.recurrence_id)
        else:
            occurrences[occurrence.recurrence_id] = occurrence
            notes += occurrence.notes
    rdates = _add_missing(main.event, occurrences)
    main.event = dataclasses.replace(main.event, exdates=tuple(sorted(exdates)), rdates=rdates)
    return _Group(main, list(occurrences.values()), notes)


def _add_missing(series, recurrence_ids):
    """Returns the rdates of a series with the changed occurrences that its rule
    doesn't give. Other apps show those too."""
    if not recurrence_ids:
        return series.rdates
    last_day = read_time(max(recurrence_ids)).date()
    missing = set(recurrence_ids) - set(list_by_rule(series, last_day))
    return tuple(sorted({*series.rdates, *missing}))


def _describe(reader, block):
    """Returns the (title, day) of an event that was not imported."""
    try:
        event = reader.read(block).event
    except CannotRead:
        title = first_by_name(read_lines(block)).get("SUMMARY")
        return (title.value[:200] if title else ""), None
    return event.title, event.start[:10]
