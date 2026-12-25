"""The SQLite file behind the store: opening, migrating and transactions."""

import contextlib
import json
import os
import sqlite3
import threading

from cryptography.exceptions import InvalidTag

from .crypto import KEY_SETTING, StoreKeyError
from .schema import MIGRATIONS

KEY_CHECK_PLACE = "meta:key_check"
KEY_CHECK_WORDS = b"kevincal store key check"


class Database:
    """One connection behind a lock, shared by every request's thread."""

    def __init__(self, path, keyring):
        self.path = path
        self.keyring = keyring
        self._lock = threading.RLock()
        _create_private_file(path)
        self._connection = sqlite3.connect(path, check_same_thread=False, isolation_level=None)
        self._connection.row_factory = sqlite3.Row
        try:
            self._configure()
            self._migrate()
            self._check_key()
        except BaseException:
            self._connection.close()
            raise

    def _configure(self):
        """Sets how SQLite writes. secure_delete wipes deleted rows."""
        self._connection.execute("PRAGMA journal_mode = WAL")
        self._connection.execute("PRAGMA synchronous = NORMAL")
        self._connection.execute("PRAGMA secure_delete = ON")
        self._connection.execute("PRAGMA busy_timeout = 5000")
        self._connection.execute("PRAGMA foreign_keys = ON")

    def _migrate(self):
        """Brings the tables up to date. Refuses a store from a newer version."""
        version = self._connection.execute("PRAGMA user_version").fetchone()[0]
        if version > len(MIGRATIONS):
            raise RuntimeError(f"The store has schema {version}, but this version knows {len(MIGRATIONS)}.")
        for step in range(version, len(MIGRATIONS)):
            # The version number is saved in the step's own transaction, so a
            # crash never leaves half a migration.
            self._connection.executescript(
                f"BEGIN IMMEDIATE;\n{MIGRATIONS[step]}\nPRAGMA user_version = {step + 1};\nCOMMIT;")

    def _check_key(self):
        """Refuses a key other than the one the store was made with."""
        row = self.row("SELECT value FROM meta WHERE name = 'key_check'")
        if row is None:
            sealed_words = self.keyring.seal(KEY_CHECK_WORDS, KEY_CHECK_PLACE)
            with self.transaction():
                self.execute("INSERT INTO meta VALUES ('key_check', ?)", (sealed_words,))
            return
        try:
            self.keyring.open(row["value"], KEY_CHECK_PLACE)
        except (InvalidTag, StoreKeyError):
            raise StoreKeyError(f"{KEY_SETTING} is not the key this store was made with.") from None

    @contextlib.contextmanager
    def transaction(self):
        """Holds the lock for one write. An error rolls everything back.

        A transaction inside another one joins it."""
        with self._lock:
            if self._connection.in_transaction:
                yield
                return
            self._connection.execute("BEGIN IMMEDIATE")
            try:
                yield
            except BaseException:
                self._connection.execute("ROLLBACK")
                raise
            self._connection.execute("COMMIT")

    def execute(self, sql, values=()):
        """Runs one statement and returns how many rows it changed."""
        with self._lock:
            return self._connection.execute(sql, values).rowcount

    def rows(self, sql, values=()):
        """Returns all rows of a query."""
        with self._lock:
            return self._connection.execute(sql, values).fetchall()

    def row(self, sql, values=()):
        """Returns the first row of a query, or None."""
        with self._lock:
            return self._connection.execute(sql, values).fetchone()

    def seal_json(self, value, place):
        """Encrypts a JSON value for one place."""
        return self.keyring.seal(json.dumps(value).encode(), place)

    def open_json(self, sealed, place):
        """Decrypts what seal_json() made."""
        return json.loads(self.keyring.open(sealed, place))

    def size_in_bytes(self):
        """Returns the size of the store's files on disk."""
        total = 0
        for suffix in ("", "-wal", "-shm"):
            with contextlib.suppress(OSError):
                total += os.path.getsize(self.path + suffix)
        return total

    def close(self):
        """Closes the connection."""
        with self._lock:
            self._connection.close()


def _create_private_file(path):
    """Makes the file readable by the service only. SQLite's other files copy its mode."""
    if path == ":memory:" or os.path.exists(path):
        return
    os.close(os.open(path, os.O_CREAT | os.O_WRONLY, 0o600))
