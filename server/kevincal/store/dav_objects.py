"""The events of a calendar as another calendar app sees them over CalDAV.

Each event is an object with a name, like a file in a folder. A series is one
object together with its changed occurrences."""

import dataclasses
import hashlib
import json

# Part of every tag. Raise it when write_object() writes the same event in another way,
# so that other apps read their events again.
FORMAT_VERSION = 1

NAME_ENDING = ".ics"

# Housekeeping writes this, and it says nothing about the event.
COLUMNS_WITHOUT_MEANING = ("written_until",)


@dataclasses.dataclass(frozen=True)
class DavObject:
    """An event's name, and a tag that is another one after each change."""

    event_id: str
    name: str
    tag: str


@dataclasses.dataclass(frozen=True)
class DavChanges:
    """What happened in a calendar: the objects that are new or different, and the
    names of those that are gone."""

    objects: list
    gone_names: list


class DavObjectStore:
    """Reads events as objects, and keeps their names in the dav_names table.

    Every method takes the person who asks, and answers for them only."""

    def __init__(self, database, calendars, events, changes, exporter):
        self.database = database
        self.calendars = calendars
        self.events = events
        self.changes = changes
        self.exporter = exporter

    def list(self, user_id, calendar_id, event_ids=None):
        """Returns the DavObjects of a calendar, or only those of some events."""
        calendar = self.calendars.get(user_id, calendar_id)
        values = {"calendar_id": calendar_id, "event_ids": None if event_ids is None else json.dumps(event_ids)}
        rows = self.database.rows(
            "SELECT events.*, event_origins.data AS origin_data FROM events "
            "LEFT JOIN event_origins ON event_origins.event_id = id "
            "WHERE calendar_id = :calendar_id AND (:event_ids IS NULL "
            "OR COALESCE(series_id, id) IN (SELECT value FROM json_each(:event_ids))) ORDER BY id", values)
        own_reminders = self.events.reminders.get_all(user_id, [row["id"] for row in rows]).reminders_by_event
        rows_by_object = {}
        for row in rows:
            rows_by_object.setdefault(row["series_id"] or row["id"], []).append(row)
        guest_parts = self._list_guest_parts(list(rows_by_object))
        names = self._list_names(list(rows_by_object))
        view = _describe_view(calendar)
        objects = []
        for row in rows:
            if row["series_id"] is None and row["deleted_at"] is None:
                tag = _make_tag(
                    view, rows_by_object[row["id"]], own_reminders, guest_parts.get(row["id"], []))
                objects.append(DavObject(row["id"], names[row["id"]], tag))
        return objects

    def find(self, user_id, calendar_id, name):
        """Returns the DavObject with a name, or None."""
        return self.find_all(user_id, calendar_id, [name]).get(name)

    def find_all(self, user_id, calendar_id, names):
        """Returns {name: DavObject} for those of the names that are there."""
        name_keys = [self._blind_name(name) for name in names]
        rows = self.database.rows(
            "SELECT event_id FROM dav_names WHERE name_key IN (SELECT value FROM json_each(?))",
            (json.dumps(name_keys),))
        event_ids = [row["event_id"] for row in rows]
        event_ids += [name.removesuffix(NAME_ENDING) for name in names]
        found = {}
        for dav_object in self.list(user_id, calendar_id, event_ids):
            # An event has one name only, also when it is asked for by its id.
            if dav_object.name in names:
                found[dav_object.name] = dav_object
        return found

    def read(self, user_id, calendar_id, dav_objects):
        """Returns {event id: the bytes of its file}."""
        event_ids = [dav_object.event_id for dav_object in dav_objects]
        return self.exporter.write_objects(user_id, calendar_id, event_ids)

    def set_name(self, event_id, calendar_id, name):
        """Keeps what another app calls an event."""
        name_key = self._blind_name(name)
        # A deleted event can have had the name. It must not come back with it.
        self.database.execute(
            "DELETE FROM dav_names WHERE name_key = ? "
            "AND event_id IN (SELECT id FROM events WHERE calendar_id = ?)", (name_key, calendar_id))
        self.database.execute(
            "INSERT INTO dav_names (event_id, name_key, data) VALUES (?, ?, ?) "
            "ON CONFLICT (event_id) DO UPDATE SET name_key = excluded.name_key, data = excluded.data",
            (event_id, name_key, self.database.seal_json({"name": name}, _data_place(event_id))))

    def make_token(self, user_id, calendar_id):
        """Returns a text that says what the person has seen of a calendar so far.
        It is another one after each change."""
        view = _describe_view(self.calendars.get(user_id, calendar_id))
        return f"{self.changes.latest()}-{_hash(view)}"

    def list_changes_since(self, user_id, calendar_id, token):
        """Returns the DavChanges since make_token() gave a token.

        Returns None when the app has to start again: the change log doesn't go back
        that far, or the person sees every event in another way now."""
        view = _describe_view(self.calendars.get(user_id, calendar_id))
        cursor, _dash, view_hash = token.partition("-")
        if not cursor.isdecimal() or view_hash != _hash(view):
            return None
        event_ids = self.changes.list_events_in(user_id, calendar_id, int(cursor))
        if event_ids is None:
            return None
        event_ids = self._find_series(event_ids)
        objects = self.list(user_id, calendar_id, event_ids)
        ids_still_there = {dav_object.event_id for dav_object in objects}
        gone_names = []
        for event_id, name in self._list_names(event_ids).items():
            if event_id not in ids_still_there:
                gone_names.append(name)
        return DavChanges(objects, gone_names)

    def _find_series(self, event_ids):
        """Returns the ids with each changed occurrence replaced by its series."""
        rows = self.database.rows(
            "SELECT id, series_id FROM events WHERE series_id IS NOT NULL "
            "AND id IN (SELECT value FROM json_each(?))", (json.dumps(event_ids),))
        series_ids = {row["id"]: row["series_id"] for row in rows}
        return sorted({series_ids.get(event_id, event_id) for event_id in event_ids})

    def _list_guest_parts(self, event_ids):
        """Returns {event id: texts} that change with the guests who were invited here.

        What they were sent isn't in it, because other apps don't see that."""
        rows = self.database.rows(
            "SELECT event_id, address_key, position, is_removed, data FROM guests "
            "WHERE event_id IN (SELECT value FROM json_each(?)) ORDER BY event_id, position, address_key",
            (json.dumps(event_ids),))
        parts = {}
        for row in rows:
            parts.setdefault(row["event_id"], []).append(f"guest={tuple(row)!r}")
        organizer_rows = self.database.rows(
            "SELECT event_id, organizer_id FROM invitations WHERE organizer_id IS NOT NULL "
            "AND event_id IN (SELECT value FROM json_each(?))", (json.dumps(event_ids),))
        for row in organizer_rows:
            parts.setdefault(row["event_id"], []).append(f"organizer={row['organizer_id']}")
        return parts

    def _list_names(self, event_ids):
        """Returns {event id: name}. What this app made is called by its id."""
        names = {event_id: event_id + NAME_ENDING for event_id in event_ids}
        rows = self.database.rows(
            "SELECT event_id, data FROM dav_names WHERE event_id IN (SELECT value FROM json_each(?))",
            (json.dumps(event_ids),))
        for row in rows:
            names[row["event_id"]] = self.database.open_json(row["data"], _data_place(row["event_id"]))["name"]
        return names

    def forget_old_names(self):
        """Removes the names of events that nobody can ask for any more."""
        self.database.execute(
            "DELETE FROM dav_names WHERE event_id NOT IN (SELECT id FROM events) "
            "AND event_id NOT IN (SELECT event_id FROM changes WHERE event_id IS NOT NULL)")

    def _blind_name(self, name):
        """Returns the token of a name. It often has the event's UID in it."""
        return self.database.keyring.blind("dav_name", name)


def _describe_view(calendar):
    """Returns a text with all that changes how a person sees every event of a
    calendar."""
    return json.dumps([FORMAT_VERSION, calendar.role, calendar.reminders, calendar.reminders_all_day])


def _make_tag(view, rows, own_reminders, guest_parts):
    """Returns the tag of an event. rows also has its changed occurrences.

    Nothing is decrypted for it, because an app asks for all tags of a calendar."""
    parts = [view, *guest_parts]
    for row in rows:
        for column in row.keys():
            if column not in COLUMNS_WITHOUT_MEANING:
                parts.append(f"{column}={row[column]!r}")
        parts.append(f"reminders={own_reminders.get(row['id'])}")
    return _hash("\n".join(parts))


def _hash(text):
    """Returns a short stand-in for a text."""
    return hashlib.sha256(text.encode()).hexdigest()[:32]


def _data_place(event_id):
    """Returns where the sealed name of an event lives."""
    return f"dav_names:{event_id}:data"
