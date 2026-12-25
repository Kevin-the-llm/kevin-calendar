"""Finds events by their words, without a readable word in the file.

Each beginning of a word becomes a blind token. A copy of the file shows how
often a token is used, but not what it says.
"""

from .words import has_all_words, list_words

# "choc" finds "chocolate". Only this much of a word is in the index. What comes
# after it is compared with the event itself.
SHORTEST_BEGINNING = 2
LONGEST_BEGINNING = 8

SEARCHED_FIELDS = ("title", "location", "description")


class SearchIndex:
    """Reads and writes the event_words table."""

    def __init__(self, database):
        self.database = database

    def write(self, event):
        """Replaces the words of an event."""
        tokens = set()
        for word in list_words(_searched_text(event)):
            tokens.add(self._blind(word[:LONGEST_BEGINNING]))
            for length in range(SHORTEST_BEGINNING, min(len(word), LONGEST_BEGINNING)):
                tokens.add(self._blind(word[:length]))
        self.database.execute(
            "INSERT INTO event_numbers (event_id) VALUES (?) ON CONFLICT DO NOTHING", (event.id,))
        row = self.database.row("SELECT number FROM event_numbers WHERE event_id = ?", (event.id,))
        self.database.execute("DELETE FROM event_words WHERE rowid = ?", (row["number"],))
        # Sorted, so that their order says nothing about the text.
        self.database.execute(
            "INSERT INTO event_words (rowid, tokens) VALUES (?, ?)",
            (row["number"], " ".join(sorted(tokens))))

    def find_rows(self, user_id, query, calendar_id=None):
        """Returns the events rows that may match, in the person's calendars.

        Check each with is_match(). calendar_id leaves out the other calendars."""
        tokens = [self._blind(word[:LONGEST_BEGINNING]) for word in list_words(query)]
        if not tokens:
            return []
        return self.database.rows(
            "SELECT events.* FROM event_words "
            "JOIN event_numbers ON number = event_words.rowid "
            "JOIN events ON events.id = event_id "
            "JOIN calendar_users ON calendar_users.calendar_id = events.calendar_id "
            "WHERE event_words MATCH :tokens AND user_id = :user_id AND deleted_at IS NULL "
            "AND (:calendar_id IS NULL OR events.calendar_id = :calendar_id)",
            {"tokens": " ".join(tokens), "user_id": user_id, "calendar_id": calendar_id})

    def list_missing(self):
        """Returns the events rows from before there was a search."""
        return self.database.rows(
            "SELECT * FROM events WHERE id NOT IN (SELECT event_id FROM event_numbers)")

    def _blind(self, word):
        """Returns the token of a word."""
        return self.database.keyring.blind("search", word)


def is_match(event, query):
    """Returns whether an event has every word of a query."""
    return has_all_words(_searched_text(event), list_words(query))


def _searched_text(event):
    """Returns all that a person can search in an event."""
    return "\n".join(getattr(event, name) for name in SEARCHED_FIELDS)
