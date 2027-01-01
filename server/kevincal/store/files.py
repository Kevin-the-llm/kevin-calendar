"""The files that people attach to events."""

import json
import secrets
import time

from ..access import sees_details
from .calendars import NotFound

MOST_BYTES_PER_PERSON = 200 * 1024 * 1024

# Long enough to finish an event, and to undo a change to one.
SECONDS_KEPT_WITHOUT_EVENT = 24 * 60 * 60


class NoRoomForFile(Exception):
    """The person's files already take all the space that they may."""


class FileStore:
    """Reads and writes the files table, and event_files, which says which events
    need a file.

    The names are not here but in the events, where they can differ."""

    def __init__(self, database, calendars, events):
        self.database = database
        self.calendars = calendars
        self.events = events

    def add(self, user_id, content, now=None):
        """Keeps a file that isn't at an event yet. Returns its id."""
        file_id = "f_" + secrets.token_hex(16)
        with self.database.transaction():
            row = self.database.row(
                "SELECT COALESCE(SUM(size), 0) AS used FROM files WHERE uploaded_by = ?", (user_id,))
            if row["used"] + len(content) > MOST_BYTES_PER_PERSON:
                raise NoRoomForFile()
            self.database.execute(
                "INSERT INTO files (id, uploaded_by, uploaded_at, size, data) VALUES (?, ?, ?, ?, ?)",
                (file_id, user_id, int(now or time.time()), len(content),
                 self.database.keyring.seal(content, _data_place(file_id))))
        return file_id

    def read(self, user_id, file_id):
        """Returns the bytes of a file, if the person may have it."""
        self.require_readable(user_id, [file_id])
        row = self.database.row("SELECT data FROM files WHERE id = ?", (file_id,))
        return self.database.keyring.open(row["data"], _data_place(file_id))

    def list_present(self, file_ids):
        """Returns those of these ids whose file is still here."""
        rows = self.database.rows(
            "SELECT id FROM files WHERE id IN (SELECT value FROM json_each(?))",
            (json.dumps(file_ids),))
        return [row["id"] for row in rows]

    def require_readable(self, user_id, file_ids):
        """Raises NotFound unless the person may have each of these files.

        Without this, someone could attach a file of others to an event of their
        own, only to read it."""
        for file_id in file_ids:
            if not self._can_read(user_id, file_id):
                raise NotFound()

    def _can_read(self, user_id, file_id):
        """Returns whether a person uploaded a file, or sees an event that has it."""
        row = self.database.row("SELECT uploaded_by FROM files WHERE id = ?", (file_id,))
        if row is None:
            return False
        if row["uploaded_by"] == user_id:
            return True
        event_rows = self.database.rows(
            "SELECT event_id FROM event_files WHERE file_id = ?", (file_id,))
        event_ids = [event_row["event_id"] for event_row in event_rows]
        roles = self.calendars.list_roles(user_id)
        for event in self.events.list_by_id(user_id, event_ids):
            if sees_details(roles[event.calendar_id], event):
                return True
        return False

    def forget_unused(self, now=None):
        """Removes the files that no event has any more. Returns how many."""
        return self.database.execute(
            "DELETE FROM files WHERE uploaded_at < ? AND id NOT IN (SELECT file_id FROM event_files)",
            (int(now or time.time()) - SECONDS_KEPT_WITHOUT_EVENT,))


def link_files(database, event):
    """Keeps which files an event needs. A deleted event still needs them, because
    it can be restored."""
    file_ids = [attachment["id"] for attachment in event.attachments]
    database.execute("DELETE FROM event_files WHERE event_id = ?", (event.id,))
    database.execute(
        "INSERT OR IGNORE INTO event_files (event_id, file_id) "
        "SELECT ?, id FROM files WHERE id IN (SELECT value FROM json_each(?))",
        (event.id, json.dumps(file_ids)))


def _data_place(file_id):
    """Returns where a sealed file lives."""
    return f"files:{file_id}:data"
