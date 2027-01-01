"""Calendars, and who has them in their list."""

import json
import secrets

from ..access import ROLES_THAT_MANAGE, ROLES_THAT_WRITE
from ..models import Calendar, Person
from .people import open_name
from .subscriptions import describe_subscription

FIRST_CALENDAR_NAME = "Personal"
FIRST_CALENDAR_COLOUR = "indigo"

SELECT_CALENDARS = (
    "SELECT calendars.id, kind, time_zone, calendars.data, role, colour, shown, position, reminders, "
    "reminders_all_day, email_reminders, email_reminders_all_day, refresh_hours, refreshed_at, problem, subscriptions.data AS subscription_data, "
    "feed_tokens.calendar_id IS NOT NULL AS has_secret_address, owner_id, people.data AS owner_data "
    "FROM calendars JOIN calendar_users ON calendar_users.calendar_id = calendars.id "
    "LEFT JOIN subscriptions ON subscriptions.calendar_id = calendars.id "
    "LEFT JOIN feed_tokens ON feed_tokens.calendar_id = calendars.id "
    "LEFT JOIN people ON people.user_id = owner_id "
    "WHERE calendar_users.user_id = ? ")


class NotFound(Exception):
    """There is no such thing, or this person may not see it."""


class LastCalendar(Exception):
    """A person must keep one calendar of their own."""


class ReadOnlyCalendar(Exception):
    """The events come from somewhere else, so nobody can change them here."""


class NotAllowed(Exception):
    """The person can see it, but not do this with it."""


class CalendarStore:
    """Reads and writes the calendars and calendar_users tables.

    Every method takes the person who asks, and answers for them only."""

    def __init__(self, database, changes):
        self.database = database
        self.changes = changes

    def role_for(self, user_id, calendar_id):
        """Returns what a person may do with a calendar, or None for nothing."""
        row = self.database.row(
            "SELECT role FROM calendar_users WHERE user_id = ? AND calendar_id = ?",
            (user_id, calendar_id))
        return row["role"] if row else None

    def list_roles(self, user_id):
        """Returns the person's role in each of their calendars, by calendar id."""
        rows = self.database.rows("SELECT calendar_id, role FROM calendar_users WHERE user_id = ?", (user_id,))
        return {row["calendar_id"]: row["role"] for row in rows}

    def require_role(self, user_id, calendar_id, roles):
        """Raises an error unless the person has one of these roles."""
        role = self.role_for(user_id, calendar_id)
        if role is None:
            raise NotFound()
        if role not in roles:
            raise NotAllowed()

    def require_owner(self, user_id, calendar_id):
        """Raises an error unless the person owns the calendar."""
        self.require_role(user_id, calendar_id, ("owner",))

    def require_writable(self, user_id, calendar_id):
        """Raises an error unless the person may change the events in a calendar."""
        role = self.role_for(user_id, calendar_id)
        if role is None:
            raise NotFound()
        row = self.database.row("SELECT kind FROM calendars WHERE id = ?", (calendar_id,))
        if row["kind"] == "subscription":
            raise ReadOnlyCalendar()
        if role not in ROLES_THAT_WRITE:
            raise NotAllowed()

    def list(self, user_id, time_zone):
        """Returns the person's calendars. Someone without one gets their first."""
        with self.database.transaction():
            if self._count_owned(user_id) == 0:
                self.create(user_id, FIRST_CALENDAR_NAME, "", time_zone, FIRST_CALENDAR_COLOUR)
            rows = self.database.rows(SELECT_CALENDARS + "ORDER BY position, calendars.rowid", (user_id,))
        return [self._read(row) for row in rows]

    def get(self, user_id, calendar_id):
        """Returns one of the person's calendars."""
        row = self.database.row(SELECT_CALENDARS + "AND calendars.id = ?", (user_id, calendar_id))
        if row is None:
            raise NotFound()
        return self._read(row)

    def create(self, user_id, name, description, time_zone, colour, kind="own"):
        """Makes a calendar at the end of the person's list."""
        calendar_id = "c_" + secrets.token_hex(12)
        with self.database.transaction():
            self.database.execute(
                "INSERT INTO calendars (id, owner_id, kind, time_zone, data) VALUES (?, ?, ?, ?, ?)",
                (calendar_id, user_id, kind, time_zone, self._seal_words(calendar_id, name, description)))
            self.database.execute(
                "INSERT INTO calendar_users (calendar_id, user_id, role, colour, shown, position) "
                "VALUES (?, ?, 'owner', ?, 1, ?)",
                (calendar_id, user_id, colour, self._next_position(user_id)))
            self.changes.add_person(user_id)
        return self.get(user_id, calendar_id)

    def add_member(self, calendar_id, user_id, role):
        """Puts a calendar at the end of someone else's list, as it looks in its
        owner's. The reminders for a subscription are none, as for its owner."""
        self.database.execute(
            "INSERT INTO calendar_users (calendar_id, user_id, role, colour, shown, position, reminders) "
            "SELECT id, :user_id, :role, colour, 1, :position, "
            "CASE WHEN kind = 'subscription' THEN '[]' ELSE '[30]' END "
            "FROM calendars JOIN calendar_users ON calendar_id = id AND user_id = owner_id WHERE id = :calendar_id",
            {"user_id": user_id, "role": role, "position": self._next_position(user_id),
             "calendar_id": calendar_id})

    def change(self, user_id, calendar_id, changes):
        """Changes the name, description or time zone for everyone."""
        with self.database.transaction():
            self.require_role(user_id, calendar_id, ROLES_THAT_MANAGE)
            calendar = self.get(user_id, calendar_id)
            name = changes.get("name", calendar.name)
            description = changes.get("description", calendar.description)
            time_zone = changes.get("time_zone", calendar.time_zone)
            self.database.execute(
                "UPDATE calendars SET time_zone = ?, data = ? WHERE id = ?",
                (time_zone, self._seal_words(calendar_id, name, description), calendar_id))
            self.changes.add_calendar(calendar_id)
        return self.get(user_id, calendar_id)

    def change_mine(self, user_id, calendar_id, changes):
        """Changes how the calendar looks in this person's list."""
        with self.database.transaction():
            calendar = self.get(user_id, calendar_id)
            colour = changes.get("colour", calendar.colour)
            shown = changes.get("shown", calendar.shown)
            position = changes.get("position", calendar.position)
            reminders = changes.get("reminders", calendar.reminders)
            reminders_all_day = changes.get("reminders_all_day", calendar.reminders_all_day)
            email_reminders = changes.get("email_reminders", calendar.email_reminders)
            email_reminders_all_day = changes.get(
                "email_reminders_all_day", calendar.email_reminders_all_day)
            self.database.execute(
                "UPDATE calendar_users SET colour = ?, shown = ?, position = ?, reminders = ?, "
                "reminders_all_day = ?, email_reminders = ?, email_reminders_all_day = ? "
                "WHERE calendar_id = ? AND user_id = ?",
                (colour, shown, position, json.dumps(reminders), json.dumps(reminders_all_day),
                 json.dumps(email_reminders), json.dumps(email_reminders_all_day),
                 calendar_id, user_id))
            self.changes.add_person(user_id)
        return self.get(user_id, calendar_id)

    def delete(self, user_id, calendar_id):
        """Deletes a calendar with everything in it."""
        with self.database.transaction():
            self.require_owner(user_id, calendar_id)
            is_own = self.get(user_id, calendar_id).kind == "own"
            if is_own and self._count_owned(user_id) == 1:
                raise LastCalendar()
            members = self.database.rows(
                "SELECT user_id FROM calendar_users WHERE calendar_id = ?", (calendar_id,))
            self.database.execute("DELETE FROM calendars WHERE id = ?", (calendar_id,))
            for member in members:
                self.changes.add_person(member["user_id"])

    def _count_owned(self, user_id):
        """Returns how many calendars of their own a person has."""
        row = self.database.row(
            "SELECT COUNT(*) AS owned FROM calendars WHERE owner_id = ? AND kind = 'own'", (user_id,))
        return row["owned"]

    def _next_position(self, user_id):
        """Returns the place after the person's last calendar."""
        row = self.database.row(
            "SELECT COALESCE(MAX(position) + 1, 0) AS next FROM calendar_users WHERE user_id = ?",
            (user_id,))
        return row["next"]

    def _seal_words(self, calendar_id, name, description):
        """Encrypts what a person typed about a calendar."""
        words = {"name": name, "description": description}
        return self.database.seal_json(words, _data_place(calendar_id))

    def _read(self, row):
        """Turns a row of SELECT_CALENDARS into a Calendar."""
        words = self.database.open_json(row["data"], _data_place(row["id"]))
        owner_name = ""
        if row["owner_data"] is not None:
            owner_name = open_name(self.database, row["owner_id"], row["owner_data"])
        return Calendar(
            id=row["id"],
            name=words["name"],
            description=words["description"],
            time_zone=row["time_zone"],
            kind=row["kind"],
            owner=Person(row["owner_id"], owner_name),
            role=row["role"],
            colour=row["colour"],
            shown=bool(row["shown"]),
            position=row["position"],
            reminders=json.loads(row["reminders"]),
            reminders_all_day=json.loads(row["reminders_all_day"]),
            email_reminders=json.loads(row["email_reminders"]),
            email_reminders_all_day=json.loads(row["email_reminders_all_day"]),
            subscription=describe_subscription(self.database, row),
            has_secret_address=bool(row["has_secret_address"]) and row["role"] == "owner")


def _data_place(calendar_id):
    """Returns where a calendar's sealed words live."""
    return f"calendars:{calendar_id}:data"
