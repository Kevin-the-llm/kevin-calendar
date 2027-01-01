"""The passwords with which other calendar apps sign in.

The app's own login lasts for minutes, and another calendar app can't renew it."""

import base64
import hashlib
import secrets
import time

from ..times import format_seconds
from .calendars import NotFound

# 120 random bits, which make 24 letters and digits.
PASSWORD_BYTES = 15
LETTERS_PER_GROUP = 4

# Each write wakes the disk, and an app can ask many times a minute.
SECONDS_BETWEEN_NOTES = 60 * 60


class AppPasswordStore:
    """Reads and writes the app_passwords table."""

    def __init__(self, database, clock=time.time):
        self.database = database
        self.clock = clock

    def make(self, user_id, name):
        """Makes a password. Returns (the AppPassword of the API, the password)."""
        password_id = "p_" + secrets.token_hex(12)
        password = _make_password()
        sealed_name = self.database.seal_json({"name": name}, _data_place(password_id))
        self.database.execute(
            "INSERT INTO app_passwords (id, user_id, password_hash, made_at, data) VALUES (?, ?, ?, ?, ?)",
            (password_id, user_id, _hash(password), int(self.clock()), sealed_name))
        row = self.database.row("SELECT * FROM app_passwords WHERE id = ?", (password_id,))
        return self._describe(row), password

    def list(self, user_id):
        """Returns the AppPasswords of the API that a person has, the oldest first."""
        rows = self.database.rows(
            "SELECT * FROM app_passwords WHERE user_id = ? ORDER BY made_at, rowid", (user_id,))
        return [self._describe(row) for row in rows]

    def remove(self, user_id, password_id):
        """Makes a password stop working."""
        removed_count = self.database.execute(
            "DELETE FROM app_passwords WHERE id = ? AND user_id = ?", (password_id, user_id))
        if removed_count == 0:
            raise NotFound()

    def find_user_id(self, password):
        """Returns whose password this is, or None."""
        row = self.database.row(
            "SELECT id, user_id, last_used_at FROM app_passwords WHERE password_hash = ?", (_hash(password),))
        if row is None:
            return None
        now = int(self.clock())
        if row["last_used_at"] is None or now - row["last_used_at"] > SECONDS_BETWEEN_NOTES:
            self.database.execute("UPDATE app_passwords SET last_used_at = ? WHERE id = ?", (now, row["id"]))
        return row["user_id"]

    def _describe(self, row):
        """Returns the AppPassword of the API."""
        last_used_at = row["last_used_at"]
        return {
            "id": row["id"],
            "name": self.database.open_json(row["data"], _data_place(row["id"]))["name"],
            "made_at": format_seconds(row["made_at"]),
            "last_used_at": None if last_used_at is None else format_seconds(last_used_at),
        }


def _make_password():
    """Returns a password like abcd-efgh-2345, which is easy to type on a phone."""
    letters = base64.b32encode(secrets.token_bytes(PASSWORD_BYTES)).decode().lower()
    groups = []
    for start in range(0, len(letters), LETTERS_PER_GROUP):
        groups.append(letters[start:start + LETTERS_PER_GROUP])
    return "-".join(groups)


def _hash(password):
    """Returns what the store keeps of a password. It is random, so it needs no
    salt. A phone may have typed it with capitals or without the dashes."""
    letters = password.replace("-", "").replace(" ", "").lower()
    return hashlib.sha256(letters.encode()).hexdigest()


def _data_place(password_id):
    """Returns where the sealed name of a password lives."""
    return f"app_passwords:{password_id}:data"
