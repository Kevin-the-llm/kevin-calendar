"""Remembers which calendar here each of a person's calendars at Google went to."""

from ..access import ROLES_THAT_WRITE


class GoogleLinkStore:
    """Reads and writes the google_links table."""

    def __init__(self, database, calendars):
        self.database = database
        self.calendars = calendars

    def find(self, user_id, google_calendar_id):
        """Returns the id of the calendar here, or None when there is none that the
        person can change."""
        row = self.database.row(
            "SELECT calendar_id FROM google_links WHERE user_id = ? AND google_key = ?",
            (user_id, self._make_key(google_calendar_id)))
        if row is None:
            return None
        if self.calendars.role_for(user_id, row["calendar_id"]) not in ROLES_THAT_WRITE:
            return None
        return row["calendar_id"]

    def remember(self, user_id, google_calendar_id, calendar_id):
        """Keeps where a calendar went. The last place counts."""
        self.database.execute(
            "INSERT INTO google_links (user_id, google_key, calendar_id) VALUES (?, ?, ?) "
            "ON CONFLICT (user_id, google_key) DO UPDATE SET calendar_id = excluded.calendar_id",
            (user_id, self._make_key(google_calendar_id), calendar_id))

    def _make_key(self, google_calendar_id):
        """Returns a blind token, because the id is often an email address."""
        return self.database.keyring.blind("google_calendar", google_calendar_id)
