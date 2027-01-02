"""The change log: which events, calendars and settings changed, in order.

An app that has seen everything up to some seq asks what came after it. That seq
is the cursor of /v1/sync and the event id of /v1/live.
"""

import threading
import time

SECONDS_KEPT = 90 * 24 * 60 * 60

# After this many changes, like an import, starting again is quicker.
MOST_CHANGES = 1000

# The changes that a person can see.
SEEN_BY_PERSON = (
    "(user_id = :user_id OR calendar_id IN "
    "(SELECT calendar_id FROM calendar_users WHERE user_id = :user_id))")


class ChangeStore:
    """Reads and writes the changes table, and wakes the live connections."""

    def __init__(self, database, clock=time.time):
        self.database = database
        self.clock = clock
        self._news = threading.Condition()
        self._news_count = 0

    def add_events(self, event_id):
        """Notes that an event changed, with the changed occurrences of a series.

        Call it before its old instances go: they say which calendar it was in."""
        self.database.execute(
            "INSERT INTO changes (changed_at, calendar_id, event_id) "
            "SELECT :now, calendar_id, id FROM events WHERE id = :id OR series_id = :id "
            "UNION SELECT :now, instances.calendar_id, event_id FROM instances "
            "JOIN events ON events.id = event_id WHERE events.id = :id OR series_id = :id",
            {"now": int(self.clock()), "id": event_id})
        self._tell()

    def add_events_for(self, user_id, event_id):
        """Notes that an event changed for one person only, with the changed
        occurrences of a series."""
        self.database.execute(
            "INSERT INTO changes (changed_at, user_id, event_id) "
            "SELECT ?, ?, id FROM events WHERE id = ? OR series_id = ?",
            (int(self.clock()), user_id, event_id, event_id))
        self._tell()

    def add_calendar(self, calendar_id):
        """Notes that a calendar changed for everyone who has it."""
        self.database.execute(
            "INSERT INTO changes (changed_at, calendar_id) VALUES (?, ?)",
            (int(self.clock()), calendar_id))
        self._tell()

    def add_person(self, user_id, starts_again=False):
        """Notes that something of one person changed: settings, or their list of
        calendars. With starts_again their apps drop what they keep."""
        self.database.execute(
            "INSERT INTO changes (changed_at, user_id, starts_again) VALUES (?, ?, ?)",
            (int(self.clock()), user_id, starts_again))
        self._tell()

    def _tell(self):
        """Wakes everyone in wait(). They read the log after this transaction,
        because it holds the store's lock."""
        with self._news:
            self._news_count += 1
            self._news.notify_all()

    def latest(self):
        """Returns the newest seq of anyone, or 0."""
        return self.database.row("SELECT COALESCE(MAX(seq), 0) AS seq FROM changes")["seq"]

    def latest_for(self, user_id):
        """Returns the newest seq that is for this person, or 0."""
        row = self.database.row(
            f"SELECT COALESCE(MAX(seq), 0) AS seq FROM changes WHERE {SEEN_BY_PERSON}",
            {"user_id": user_id})
        return row["seq"]

    def list_events_since(self, user_id, cursor):
        """Returns the ids of the events that changed after cursor.

        Returns None when the app has to start again: the log doesn't go back that
        far, the cursor is from another store, there are too many, or the person
        may see something else now."""
        if not self._reaches_back_to(cursor):
            return None
        starts_again = self.database.row(
            "SELECT 1 FROM changes WHERE seq > ? AND user_id = ? AND starts_again", (cursor, user_id))
        if starts_again is not None:
            return None
        rows = self.database.rows(
            "SELECT DISTINCT event_id FROM changes "
            f"WHERE seq > :cursor AND event_id IS NOT NULL AND {SEEN_BY_PERSON} LIMIT :limit",
            {"user_id": user_id, "cursor": cursor, "limit": MOST_CHANGES + 1})
        if len(rows) > MOST_CHANGES:
            return None
        return [row["event_id"] for row in rows]

    def list_events_in(self, user_id, calendar_id, cursor):
        """Returns the ids of the events that changed in a calendar after cursor, or
        for this person only. An event that left the calendar counts too.

        Returns None when the log doesn't go back that far."""
        if not self._reaches_back_to(cursor):
            return None
        rows = self.database.rows(
            "SELECT DISTINCT event_id FROM changes WHERE seq > :cursor AND event_id IS NOT NULL "
            "AND (calendar_id = :calendar_id OR (user_id = :user_id "
            "AND event_id IN (SELECT id FROM events WHERE calendar_id = :calendar_id)))",
            {"user_id": user_id, "calendar_id": calendar_id, "cursor": cursor})
        return [row["event_id"] for row in rows]

    def _reaches_back_to(self, cursor):
        """Returns whether the log has everything after cursor. It doesn't when the
        cursor is too old or from another store."""
        oldest = self.database.row("SELECT COALESCE(MIN(seq), 1) AS seq FROM changes")["seq"]
        return oldest - 1 <= cursor <= self.latest()

    def wait(self, user_id, seen, timeout):
        """Waits until there is a change for the person after the seq seen.

        Returns its seq, or None when nothing came in timeout seconds."""
        deadline = time.monotonic() + timeout
        while True:
            with self._news:
                news_count = self._news_count
            latest = self.latest_for(user_id)
            if latest > seen:
                return latest
            with self._news:
                seconds_left = deadline - time.monotonic()
                has_news = self._news.wait_for(lambda: self._news_count != news_count, seconds_left)
            if not has_news:
                return None

    def forget_old(self):
        """Removes old changes. The newest one stays, so that seq can't start over
        from the app's view."""
        self.database.execute(
            "DELETE FROM changes WHERE changed_at < ? AND seq < (SELECT MAX(seq) FROM changes)",
            (int(self.clock()) - SECONDS_KEPT,))
