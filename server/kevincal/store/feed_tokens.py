"""The secret addresses at which other apps can read a calendar."""

import hashlib
import secrets
import time

from .calendars import NotFound, ReadOnlyCalendar


class FeedTokenStore:
    """Reads and writes the feed_tokens table."""

    def __init__(self, database, changes, calendars):
        self.database = database
        self.changes = changes
        self.calendars = calendars

    def make(self, user_id, calendar_id):
        """Returns a new token for a calendar. An older one stops working."""
        token = secrets.token_urlsafe(32)
        with self.database.transaction():
            self.calendars.require_owner(user_id, calendar_id)
            if self.calendars.get(user_id, calendar_id).kind != "own":
                raise ReadOnlyCalendar()
            self.database.execute(
                "INSERT INTO feed_tokens (calendar_id, token_hash, made_at) VALUES (?, ?, ?) "
                "ON CONFLICT (calendar_id) DO UPDATE SET token_hash = excluded.token_hash, "
                "made_at = excluded.made_at", (calendar_id, _hash(token), int(time.time())))
            self.changes.add_calendar(calendar_id)
        return token

    def remove(self, user_id, calendar_id):
        """Makes a calendar's secret address stop working."""
        with self.database.transaction():
            self.calendars.require_owner(user_id, calendar_id)
            self.database.execute("DELETE FROM feed_tokens WHERE calendar_id = ?", (calendar_id,))
            self.changes.add_calendar(calendar_id)

    def find_calendar(self, token):
        """Returns (owner's id, calendar id) for a token. Raises NotFound."""
        row = self.database.row(
            "SELECT owner_id, calendar_id FROM feed_tokens JOIN calendars ON calendars.id = calendar_id "
            "WHERE token_hash = ?", (_hash(token),))
        if row is None:
            raise NotFound()
        return row["owner_id"], row["calendar_id"]


def _hash(token):
    """Returns what the store keeps of a token. It is random, so it needs no salt."""
    return hashlib.sha256(token.encode()).hexdigest()
