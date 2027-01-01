"""The reminders that people set on single events. Those of a calendar are in
calendar_users."""

import json


class ReminderStore:
    """Reads and writes the event_users table, or the event_emails table for the
    reminders that come as an email.

    A person's reminders for a series also count for its changed occurrences,
    unless one has its own."""

    def __init__(self, database, changes, table="event_users"):
        self.database = database
        self.changes = changes
        self.table = table

    def has_any(self, user_id):
        """Returns whether the person has reminders of their own for any event."""
        row = self.database.row(f"SELECT 1 FROM {self.table} WHERE user_id = ? LIMIT 1", (user_id,))
        return row is not None

    def get(self, user_id, event):
        """Returns the person's own reminders for an event, or None."""
        return self.get_all(user_id, [event.id, event.series_id]).find(event.id, event.series_id)

    def get_all(self, user_id, event_ids):
        """Returns the person's own reminders for some events. None ids are skipped."""
        rows = self.database.rows(
            f"SELECT event_id, reminders FROM {self.table} "
            "WHERE user_id = ? AND event_id IN (SELECT value FROM json_each(?))",
            (user_id, json.dumps(event_ids)))
        return OwnReminders({row["event_id"]: json.loads(row["reminders"]) for row in rows})

    def set(self, user_id, event_id, reminders):
        """Saves the person's own reminders for an event. None takes them away."""
        if reminders is None:
            self.database.execute(
                f"DELETE FROM {self.table} WHERE event_id = ? AND user_id = ?", (event_id, user_id))
        else:
            self.database.execute(
                f"INSERT INTO {self.table} (event_id, user_id, reminders) VALUES (?, ?, ?) "
                "ON CONFLICT (event_id, user_id) DO UPDATE SET reminders = excluded.reminders",
                (event_id, user_id, json.dumps(reminders)))
        self.changes.add_events_for(user_id, event_id)

    def copy(self, old_event_id, new_event_id):
        """Gives a new event everyone's reminders for an old one."""
        self.database.execute(
            f"INSERT INTO {self.table} (event_id, user_id, reminders) "
            f"SELECT ?, user_id, reminders FROM {self.table} WHERE event_id = ?",
            (new_event_id, old_event_id))


class OwnReminders:
    """One person's own reminders, by event id."""

    def __init__(self, reminders_by_event):
        self.reminders_by_event = reminders_by_event

    def find(self, event_id, series_id):
        """Returns those of an event, else of its series, else None."""
        if event_id in self.reminders_by_event:
            return self.reminders_by_event[event_id]
        return self.reminders_by_event.get(series_id)
