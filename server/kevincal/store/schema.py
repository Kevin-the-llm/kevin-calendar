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
    """
    CREATE TABLE calendars (
        id TEXT PRIMARY KEY,
        owner_id TEXT NOT NULL,
        kind TEXT NOT NULL,
        time_zone TEXT NOT NULL,
        data BLOB NOT NULL
    );

    -- Who has each calendar in their list, and how it looks there.
    CREATE TABLE calendar_users (
        calendar_id TEXT NOT NULL REFERENCES calendars (id) ON DELETE CASCADE,
        user_id TEXT NOT NULL,
        role TEXT NOT NULL,
        colour TEXT NOT NULL,
        shown INTEGER NOT NULL,
        position INTEGER NOT NULL,
        PRIMARY KEY (calendar_id, user_id)
    );
    CREATE INDEX calendar_users_by_user ON calendar_users (user_id);

    -- field_revisions is JSON: the revision at which each field last changed.
    CREATE TABLE events (
        id TEXT PRIMARY KEY,
        calendar_id TEXT NOT NULL REFERENCES calendars (id) ON DELETE CASCADE,
        all_day INTEGER NOT NULL,
        start_local TEXT NOT NULL,
        end_local TEXT NOT NULL,
        time_zone TEXT,
        end_time_zone TEXT,
        status TEXT NOT NULL,
        busy INTEGER NOT NULL,
        visibility TEXT NOT NULL,
        revision INTEGER NOT NULL,
        field_revisions TEXT NOT NULL,
        deleted_at INTEGER,
        data BLOB NOT NULL
    );
    CREATE INDEX events_by_calendar ON events (calendar_id);

    -- Each time an event happens. The times are UTC, or days for all_day.
    CREATE TABLE instances (
        event_id TEXT NOT NULL REFERENCES events (id) ON DELETE CASCADE,
        calendar_id TEXT NOT NULL REFERENCES calendars (id) ON DELETE CASCADE,
        all_day INTEGER NOT NULL,
        starts TEXT NOT NULL,
        ends TEXT NOT NULL
    );
    CREATE INDEX instances_by_event ON instances (event_id);
    CREATE INDEX instances_by_start ON instances (calendar_id, all_day, starts);
    """,
    """
    -- exdates is JSON: the occurrences of a series that were deleted.
    -- written_until is the last day that instances holds a series for.
    ALTER TABLE events ADD COLUMN rrule TEXT;
    ALTER TABLE events ADD COLUMN exdates TEXT NOT NULL DEFAULT '[]';
    ALTER TABLE events ADD COLUMN written_until TEXT;

    -- An occurrence that was changed by itself is an event with these two.
    ALTER TABLE events ADD COLUMN series_id TEXT REFERENCES events (id) ON DELETE CASCADE;
    ALTER TABLE events ADD COLUMN recurrence_id TEXT;
    CREATE INDEX events_by_series ON events (series_id, recurrence_id);

    -- The start that this instance has by the rule of its series.
    ALTER TABLE instances ADD COLUMN occurrence TEXT;
    """,
    """
    -- What changed, in order. A row is for one person, or for everyone who has
    -- the calendar. AUTOINCREMENT never uses a number twice. No references: a
    -- change outlives what it is about.
    CREATE TABLE changes (
        seq INTEGER PRIMARY KEY AUTOINCREMENT,
        changed_at INTEGER NOT NULL,
        user_id TEXT,
        calendar_id TEXT,
        event_id TEXT
    );
    CREATE INDEX changes_by_person ON changes (user_id, seq);
    CREATE INDEX changes_by_calendar ON changes (calendar_id, seq);

    -- The answers to writes, by their Idempotency-Key.
    CREATE TABLE answers (
        user_id TEXT NOT NULL,
        key TEXT NOT NULL,
        call TEXT NOT NULL,
        answered_at INTEGER NOT NULL,
        status INTEGER NOT NULL,
        data BLOB NOT NULL,
        PRIMARY KEY (user_id, key, call)
    );
    CREATE INDEX answers_by_time ON answers (answered_at);
    """,
    """
    -- JSON: minutes before the start. An all-day event starts at midnight.
    ALTER TABLE calendar_users ADD COLUMN reminders TEXT NOT NULL DEFAULT '[30]';
    ALTER TABLE calendar_users ADD COLUMN reminders_all_day TEXT NOT NULL DEFAULT '[]';

    -- What one person set for themselves on an event, in place of the above.
    CREATE TABLE event_users (
        event_id TEXT NOT NULL REFERENCES events (id) ON DELETE CASCADE,
        user_id TEXT NOT NULL,
        reminders TEXT NOT NULL,
        PRIMARY KEY (event_id, user_id)
    );
    """,
    """
    -- The search needs a number for each event.
    CREATE TABLE event_numbers (
        number INTEGER PRIMARY KEY,
        event_id TEXT NOT NULL UNIQUE REFERENCES events (id) ON DELETE CASCADE
    );

    -- One set of blind tokens per event, under its number. detail=none keeps no
    -- positions, and content='' no copy, so the text can't be put together again.
    CREATE VIRTUAL TABLE event_words USING fts5 (
        tokens, content='', contentless_delete=1, detail=none, tokenize='unicode61');

    CREATE TRIGGER forget_event_words AFTER DELETE ON event_numbers BEGIN
        DELETE FROM event_words WHERE rowid = OLD.number;
    END;
    """,
    """
    -- JSON: the occurrences that an imported series has beside its rule.
    ALTER TABLE events ADD COLUMN rdates TEXT NOT NULL DEFAULT '[]';

    -- Where an imported event came from. uid_key is a blind token of its UID, and
    -- content_key one of all that the file said about it. data is sealed: the UID
    -- and the properties that the app doesn't know, for the export.
    CREATE TABLE event_origins (
        event_id TEXT PRIMARY KEY REFERENCES events (id) ON DELETE CASCADE,
        uid_key TEXT NOT NULL,
        content_key TEXT NOT NULL,
        data BLOB NOT NULL
    );
    CREATE INDEX event_origins_by_uid ON event_origins (uid_key);
    """,
    """
    -- For a calendar of the kind "subscription". The times are in seconds. problem
    -- is a word for why the last try failed. data is sealed: the address, or the
    -- country of the holidays, and the version of the file that was read last.
    CREATE TABLE subscriptions (
        calendar_id TEXT PRIMARY KEY REFERENCES calendars (id) ON DELETE CASCADE,
        refresh_hours INTEGER NOT NULL,
        tried_at INTEGER,
        refreshed_at INTEGER,
        problem TEXT,
        data BLOB NOT NULL
    );

    -- Secret addresses. Only a hash is kept, so the file doesn't give them away.
    CREATE TABLE feed_tokens (
        calendar_id TEXT PRIMARY KEY REFERENCES calendars (id) ON DELETE CASCADE,
        token_hash TEXT NOT NULL UNIQUE,
        made_at INTEGER NOT NULL
    );
    """,
    """
    -- The role for people who sign in for the first time later, or null.
    ALTER TABLE calendars ADD COLUMN everyone_role TEXT;

    -- Who asks whom to share a calendar.
    CREATE TABLE share_requests (
        id TEXT PRIMARY KEY,
        asked_by TEXT NOT NULL,
        asked_of TEXT NOT NULL,
        asked_at INTEGER NOT NULL,
        UNIQUE (asked_by, asked_of)
    );

    -- 1 when the person's apps have to start their copy again.
    ALTER TABLE changes ADD COLUMN starts_again INTEGER NOT NULL DEFAULT 0;
    """,
    """
    -- Where a person's calendars at Google went. google_key is a blind token of
    -- Google's id, which is often an email address.
    CREATE TABLE google_links (
        user_id TEXT NOT NULL,
        google_key TEXT NOT NULL,
        calendar_id TEXT NOT NULL REFERENCES calendars (id) ON DELETE CASCADE,
        PRIMARY KEY (user_id, google_key)
    );
    CREATE INDEX google_links_by_calendar ON google_links (calendar_id);
    """,
    """
    -- The plans that Kevin's inbox has. plan_id is an event, or a series for the
    -- next time it happens. content_key is a blind token of what was sent.
    CREATE TABLE reported_plans (
        user_id TEXT NOT NULL,
        plan_id TEXT NOT NULL,
        content_key TEXT NOT NULL,
        ends TEXT NOT NULL,
        PRIMARY KEY (user_id, plan_id)
    );

    -- Who wrote an event, if that was one person of this household.
    CREATE TABLE event_authors (
        event_id TEXT PRIMARY KEY REFERENCES events (id) ON DELETE CASCADE,
        user_id TEXT NOT NULL
    );
    """,
    """
    -- When single occurrences of a series were deleted, for the trash. That they
    -- are deleted is in the exdates of the series.
    CREATE TABLE deleted_occurrences (
        event_id TEXT NOT NULL REFERENCES events (id) ON DELETE CASCADE,
        recurrence_id TEXT NOT NULL,
        deleted_at INTEGER NOT NULL,
        PRIMARY KEY (event_id, recurrence_id)
    );
    CREATE INDEX events_by_deletion ON events (deleted_at) WHERE deleted_at IS NOT NULL;
    """,
    """
    -- Who is invited to an event that someone here organizes. Those of an event
    -- from elsewhere are in event_origins. address_key is a blind token. sent_key
    -- is one of what they were sent last, or null. Someone who was taken off the
    -- list stays until they know.
    CREATE TABLE guests (
        event_id TEXT NOT NULL REFERENCES events (id) ON DELETE CASCADE,
        address_key TEXT NOT NULL,
        position INTEGER NOT NULL,
        is_removed INTEGER NOT NULL DEFAULT 0,
        sent_key TEXT,
        data BLOB NOT NULL,
        PRIMARY KEY (event_id, address_key)
    );

    -- organizer_id is the person here who invites, or null when it is someone
    -- else. my_answer is null for an organizer. is_reply_due is 1 when the
    -- organizer doesn't know the answer yet. data is sealed: the organizer, and
    -- the address that was invited.
    CREATE TABLE invitations (
        event_id TEXT PRIMARY KEY REFERENCES events (id) ON DELETE CASCADE,
        organizer_id TEXT,
        my_answer TEXT,
        is_reply_due INTEGER NOT NULL DEFAULT 0,
        sequence INTEGER NOT NULL DEFAULT 0,
        sent_key TEXT,
        data BLOB NOT NULL
    );
    """,
    """
    -- The files at events. data is sealed. uploaded_at is in seconds.
    CREATE TABLE files (
        id TEXT PRIMARY KEY,
        uploaded_by TEXT NOT NULL,
        uploaded_at INTEGER NOT NULL,
        size INTEGER NOT NULL,
        data BLOB NOT NULL
    );
    CREATE INDEX files_by_person ON files (uploaded_by, size);

    CREATE TABLE event_files (
        event_id TEXT NOT NULL REFERENCES events (id) ON DELETE CASCADE,
        file_id TEXT NOT NULL REFERENCES files (id) ON DELETE CASCADE,
        PRIMARY KEY (event_id, file_id)
    );
    CREATE INDEX event_files_by_file ON event_files (file_id);
    """,
    """
    -- The passwords of other calendar apps, which can't ask LibreChat. Only a hash is
    -- kept. data is sealed: the name that the person gave it.
    CREATE TABLE app_passwords (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        password_hash TEXT NOT NULL UNIQUE,
        made_at INTEGER NOT NULL,
        last_used_at INTEGER,
        data BLOB NOT NULL
    );
    CREATE INDEX app_passwords_by_user ON app_passwords (user_id);

    -- What another calendar app calls an event that it made. name_key is a blind
    -- token of the name. No reference: an app can ask for it after the event is gone.
    CREATE TABLE dav_names (
        event_id TEXT PRIMARY KEY,
        name_key TEXT NOT NULL,
        data BLOB NOT NULL
    );
    CREATE INDEX dav_names_by_name ON dav_names (name_key);
    """,
    """
    -- The underscore is no part of a word any more. The next start writes the words
    -- of every event again.
    DELETE FROM event_numbers;
    """,
]
