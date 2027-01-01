"""Where imported events came from, so that the same file can come in again."""

import json


class OriginStore:
    """Reads and writes the event_origins table."""

    def __init__(self, database):
        self.database = database

    def find_event(self, calendar_id, uid):
        """Returns (events row, content key) for a UID in a calendar, or None.

        One occurrence without its series is found by more than its UID.

        An event that was made here has its own id as its UID in an export."""
        # The plus keeps SQLite from going through the whole calendar each time.
        row = self.database.row(
            "SELECT events.*, content_key FROM event_origins JOIN events ON events.id = event_id "
            "WHERE uid_key = ? AND +calendar_id = ? AND +series_id IS NULL "
            "ORDER BY deleted_at IS NOT NULL", (self._blind_uid(uid), calendar_id))
        if row is not None:
            return row, row["content_key"]
        row = self.database.row(
            "SELECT * FROM events WHERE id = ? AND calendar_id = ? AND series_id IS NULL", (uid, calendar_id))
        return (row, None) if row else None

    def make_content_key(self, text):
        """Returns a token that is the same for the same text."""
        return self.database.keyring.blind("import", text)

    def write(self, event_id, uid, content_key, extra, exported_uid=None):
        """Keeps where an event came from. extra holds lines for the export.

        uid is what find_event() looks for. exported_uid is for when the file has
        another one."""
        self.database.execute(
            "INSERT INTO event_origins (event_id, uid_key, content_key, data) VALUES (?, ?, ?, ?) "
            "ON CONFLICT (event_id) DO UPDATE SET uid_key = excluded.uid_key, "
            "content_key = excluded.content_key, data = excluded.data",
            (event_id, self._blind_uid(uid), content_key,
             self.database.seal_json({"uid": exported_uid or uid, "extra": extra}, _data_place(event_id))))

    def find_content_key(self, event_id):
        """Returns the content key of an event, or an empty one."""
        row = self.database.row("SELECT content_key FROM event_origins WHERE event_id = ?", (event_id,))
        return row["content_key"] if row else ""

    def list(self, calendar_id, event_ids=None):
        """Returns {event id: (UID, extra lines)} for the imported events in a calendar.

        event_ids leaves out all other events. A series in it brings its changed
        occurrences along."""
        rows = self.database.rows(
            "SELECT event_id, event_origins.data FROM event_origins "
            "JOIN events ON events.id = event_id WHERE calendar_id = :calendar_id AND (:event_ids IS NULL "
            "OR COALESCE(series_id, id) IN (SELECT value FROM json_each(:event_ids)))",
            {"calendar_id": calendar_id, "event_ids": None if event_ids is None else json.dumps(event_ids)})
        origins = {}
        for row in rows:
            data = self.database.open_json(row["data"], _data_place(row["event_id"]))
            origins[row["event_id"]] = (data["uid"], data["extra"])
        return origins

    def copy_extra(self, old_event_id, new_event_id):
        """Gives a new event what the export needs of an old one, but not its UID."""
        row = self.database.row("SELECT data FROM event_origins WHERE event_id = ?", (old_event_id,))
        if row is None:
            return
        extra = self.database.open_json(row["data"], _data_place(old_event_id))["extra"]
        self.write(new_event_id, new_event_id, "", extra)

    def read_extra(self, event_id):
        """Returns the lines that an event keeps for the export."""
        return self._read_data(event_id)["extra"]

    def find_uid(self, event_id):
        """Returns the UID that other apps know an event by."""
        return self._read_data(event_id)["uid"]

    def _read_data(self, event_id):
        """Returns the sealed part of an origin. An event that was made here has
        its own id as its UID."""
        row = self.database.row("SELECT data FROM event_origins WHERE event_id = ?", (event_id,))
        if row is None:
            return {"uid": event_id, "extra": []}
        return self.database.open_json(row["data"], _data_place(event_id))

    def replace_extra(self, event_id, extra):
        """Changes the lines that an event keeps. Nothing happens without any."""
        data = self._read_data(event_id)
        if data["extra"] == extra:
            return
        self.database.execute(
            "UPDATE event_origins SET data = ? WHERE event_id = ?",
            (self.database.seal_json({**data, "extra": extra}, _data_place(event_id)), event_id))

    def forget_content(self, event_id):
        """Lets the same file count as new when it comes again."""
        self.database.execute("UPDATE event_origins SET content_key = '' WHERE event_id = ?", (event_id,))

    def list_by_uid(self, uid):
        """Returns the rows of the events with a UID, in all calendars."""
        return self.database.rows(
            "SELECT events.* FROM events LEFT JOIN event_origins ON event_id = id "
            "WHERE series_id IS NULL AND (id IN (SELECT event_id FROM event_origins WHERE uid_key = ?) "
            "OR (id = ? AND event_id IS NULL)) ORDER BY deleted_at IS NOT NULL",
            (self._blind_uid(uid), uid))

    def _blind_uid(self, uid):
        """Returns the token of a UID."""
        return self.database.keyring.blind("uid", uid)


def _data_place(event_id):
    """Returns where the sealed part of an origin lives."""
    return f"event_origins:{event_id}:data"
