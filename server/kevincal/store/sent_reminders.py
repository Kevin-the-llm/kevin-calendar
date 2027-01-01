"""Which reminders went out by email, so that a restart sends none again."""


class SentReminderStore:
    """Reads and writes the sent_reminders table."""

    def __init__(self, database):
        self.database = database

    def has(self, user_id, reminder):
        """Returns whether a person got a reminder already."""
        row = self.database.row(
            "SELECT 1 FROM sent_reminders WHERE user_id = ? AND event_id = ? AND due_at = ?",
            _key(user_id, reminder))
        return row is not None

    def add(self, user_id, reminder):
        """Keeps that a person got a reminder."""
        self.database.execute(
            "INSERT OR IGNORE INTO sent_reminders (user_id, event_id, due_at) VALUES (?, ?, ?)",
            _key(user_id, reminder))

    def forget_before(self, moment):
        """Removes the reminders that were due before a UTC datetime."""
        self.database.execute(
            "DELETE FROM sent_reminders WHERE due_at < ?", (int(moment.timestamp()),))


def _key(user_id, reminder):
    """Returns what tells one reminder from another. A moved event reminds again."""
    return user_id, reminder.instance["event_id"], int(reminder.at.timestamp())
