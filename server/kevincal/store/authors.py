"""Who wrote an event, as long as that is one person.

Kevin's inbox trusts a person's own words more than those of others. Who may
write in a calendar now doesn't tell that: someone else may have left it."""


class AuthorStore:
    """Reads and writes the event_authors table.

    An event without a row has words of more than one person, or came from a file,
    a subscription or the time before this table."""

    def __init__(self, database):
        self.database = database

    def is_only_author(self, user_id, event_id):
        """Returns whether a person wrote all of an event."""
        return self.database.row(
            "SELECT 1 FROM event_authors WHERE event_id = ? AND user_id = ?",
            (event_id, user_id)) is not None

    def start(self, event_id, user_id):
        """Keeps who wrote a new event."""
        self.database.execute(
            "INSERT INTO event_authors (event_id, user_id) VALUES (?, ?)", (event_id, user_id))

    def forget_others(self, event_id, user_id):
        """Someone changed an event: another person is no longer its only author.
        user_id is None when the change is nobody's here."""
        self.database.execute(
            "DELETE FROM event_authors WHERE event_id = ? AND user_id IS NOT ?", (event_id, user_id))
