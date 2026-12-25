"""The encrypted store: keys, migrations and transactions."""

import os
import sqlite3
import stat
import tempfile
import unittest

from cryptography.exceptions import InvalidTag

from kevincal.models import Person
from kevincal.store.changes import ChangeStore
from kevincal.store.crypto import Keyring, StoreKeyError, make_store_key
from kevincal.store.database import Database
from kevincal.store.people import PeopleStore
from tests.service_for_tests import STORE_KEY, make_database


def make_people(database):
    """Makes the store of people, for a home in UTC."""
    return PeopleStore(database, ChangeStore(database), "UTC")


class KeyringTest(unittest.TestCase):
    def test_a_sealed_value_opens_only_in_its_own_place(self):
        keyring = Keyring(STORE_KEY)
        sealed = keyring.seal(b"Dentist", "events:1:data")
        self.assertNotIn(b"Dentist", sealed)
        self.assertEqual(keyring.open(sealed, "events:1:data"), b"Dentist")
        with self.assertRaises(InvalidTag):
            keyring.open(sealed, "events:2:data")

    def test_blind_tokens_match_within_a_scope_only(self):
        keyring = Keyring(STORE_KEY)
        self.assertEqual(keyring.blind("uid", "a"), keyring.blind("uid", "a"))
        self.assertNotEqual(keyring.blind("uid", "a"), keyring.blind("word", "a"))

    def test_the_key_comes_from_the_environment(self):
        Keyring.from_environment({"KEVINCAL_STORE_KEY": make_store_key()})
        for wrong_key in ("", "not base64!", "c2hvcnQ="):
            with self.subTest(key=wrong_key), self.assertRaises(StoreKeyError):
                Keyring.from_environment({"KEVINCAL_STORE_KEY": wrong_key})


class DatabaseFileTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = os.path.join(folder.name, "kevincal.db")

    def open_database(self, store_key=STORE_KEY):
        """Opens the file, and closes it after the test."""
        database = Database(self.path, Keyring(store_key))
        self.addCleanup(database.close)
        return database

    def test_people_are_kept_and_their_names_are_not_readable(self):
        people = make_people(self.open_database())
        people.remember(Person("u_1", "Alexandra"))
        reopened_people = make_people(self.open_database())
        self.assertEqual(reopened_people.everyone(), [Person("u_1", "Alexandra")])
        for suffix in ("", "-wal"):
            with open(self.path + suffix, "rb") as store_file:
                self.assertNotIn(b"Alexandra", store_file.read())

    def test_only_the_service_can_read_the_file(self):
        self.open_database()
        self.assertEqual(stat.S_IMODE(os.stat(self.path).st_mode), 0o600)

    def test_another_key_is_refused(self):
        self.open_database()
        with self.assertRaises(StoreKeyError):
            self.open_database(store_key=bytes(32))

    def test_a_store_from_a_newer_version_is_refused(self):
        self.open_database()
        connection = sqlite3.connect(self.path)
        connection.execute("PRAGMA user_version = 999")
        connection.close()
        with self.assertRaises(RuntimeError):
            self.open_database()


class TransactionTest(unittest.TestCase):
    def test_an_error_rolls_back_joined_transactions_too(self):
        database = make_database()
        self.addCleanup(database.close)
        with self.assertRaises(ZeroDivisionError):
            with database.transaction():
                with database.transaction():
                    database.execute("INSERT INTO settings VALUES ('u_1', '{}')")
                raise ZeroDivisionError
        self.assertEqual(database.rows("SELECT * FROM settings"), [])


class PeopleTest(unittest.TestCase):
    def test_a_new_name_replaces_the_old_one(self):
        database = make_database()
        self.addCleanup(database.close)
        people = make_people(database)
        people.remember(Person("u_1", "Alex"))
        people.remember(Person("u_1", "Alexandra"))
        self.assertEqual(people.everyone(), [Person("u_1", "Alexandra")])


if __name__ == "__main__":
    unittest.main()
