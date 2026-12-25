"""The store's tables and their migrations.

MIGRATIONS[n] takes schema version n to n + 1. Add new steps at the end, and
never edit one that has shipped.

Readable in the file: ids, times, zones, repeat rules, flags and settings.
Sealed: every title, description, place, link, name and address.
Blinded: search words, iCalendar UIDs and attendee addresses.
"""

MIGRATIONS = [
    """
    CREATE TABLE meta (name TEXT PRIMARY KEY, value BLOB NOT NULL);

    CREATE TABLE people (
        user_id TEXT PRIMARY KEY,
        first_seen INTEGER NOT NULL,
        data BLOB NOT NULL
    );

    CREATE TABLE settings (
        user_id TEXT PRIMARY KEY,
        data TEXT NOT NULL
    );
    """,
]
