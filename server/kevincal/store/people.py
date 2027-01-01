"""Who has signed in, and their settings."""

import dataclasses
import json
import time

from ..models import Person, Settings


class PeopleStore:
    """Reads and writes the people and settings tables."""

    def __init__(self, database, changes, default_time_zone):
        self.database = database
        self.changes = changes
        self.default_time_zone = default_time_zone

    def knows(self, person):
        """Returns whether everything about a person is kept already."""
        return self._saved_name(person.id) == person.name

    def remember(self, person):
        """Keeps a person who signed in. Returns whether it is their first time."""
        is_new = self._saved_name(person.id) is None
        sealed_data = self.database.seal_json({"name": person.name}, _data_place(person.id))
        with self.database.transaction():
            self.database.execute(
                "INSERT INTO people (user_id, first_seen, data) VALUES (?, ?, ?) "
                "ON CONFLICT (user_id) DO UPDATE SET data = excluded.data",
                (person.id, int(time.time()), sealed_data))
        return is_new

    def find(self, user_id):
        """Returns someone who has signed in before, or None."""
        name = self._saved_name(user_id)
        return None if name is None else Person(user_id, name)

    def _saved_name(self, user_id):
        """Returns the name kept for a person, or None for a new one."""
        row = self.database.row("SELECT data FROM people WHERE user_id = ?", (user_id,))
        if row is None:
            return None
        return open_name(self.database, user_id, row["data"])

    def everyone(self):
        """Returns everyone who has signed in, the first one first."""
        people = []
        for row in self.database.rows("SELECT user_id, data FROM people ORDER BY first_seen, user_id"):
            people.append(Person(row["user_id"], open_name(self.database, row["user_id"], row["data"])))
        return people

    def settings(self, user_id):
        """Returns a person's settings, with defaults for what they never set."""
        settings = Settings(time_zone=self.default_time_zone)
        row = self.database.row("SELECT data FROM settings WHERE user_id = ?", (user_id,))
        if row is None:
            return settings
        return dataclasses.replace(settings, **json.loads(row["data"]))

    def change_settings(self, user_id, changes):
        """Saves the given fields, keeps the others, and returns the result."""
        with self.database.transaction():
            row = self.database.row("SELECT data FROM settings WHERE user_id = ?", (user_id,))
            saved = json.loads(row["data"]) if row else {}
            saved.update(changes)
            self.database.execute(
                "INSERT OR REPLACE INTO settings (user_id, data) VALUES (?, ?)",
                (user_id, json.dumps(saved)))
            self.changes.add_person(user_id)
        return self.settings(user_id)


def open_name(database, user_id, sealed_data):
    """Returns the name in a row of the people table."""
    return database.open_json(sealed_data, _data_place(user_id))["name"]


def _data_place(user_id):
    """Returns where a person's sealed data lives."""
    return f"people:{user_id}:data"
