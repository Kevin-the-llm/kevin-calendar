"""Who in the household has a calendar beside its owner, and who asks for one."""

import secrets
import time

from ..access import ROLES_THAT_MANAGE, SHARED_ROLES_OF_SUBSCRIPTIONS
from ..models import Person
from .calendars import NotFound
from .people import open_name


class CannotShare(Exception):
    """This can't be shared like that. The message is safe to show."""


class ShareStore:
    """Reads and writes the other people's rows of calendar_users, and
    share_requests."""

    def __init__(self, database, changes, calendars):
        self.database = database
        self.changes = changes
        self.calendars = calendars

    def list(self, user_id, calendar_id):
        """Returns the Shares of the API: everyone who has a calendar."""
        self.calendars.require_role(user_id, calendar_id, ROLES_THAT_MANAGE)
        rows = self.database.rows(
            "SELECT calendar_users.user_id, role, data FROM calendar_users "
            "JOIN people ON people.user_id = calendar_users.user_id "
            "WHERE calendar_id = ? ORDER BY role != 'owner', first_seen", (calendar_id,))
        shares = []
        for row in rows:
            person = Person(row["user_id"], open_name(self.database, row["user_id"], row["data"]))
            shares.append((person, row["role"]))
        return shares, self._find_everyone_role(calendar_id)

    def set(self, user_id, calendar_id, member_id, role):
        """Gives someone a role in a calendar. None takes them off it."""
        with self.database.transaction():
            leaves_by_themselves = member_id == user_id and role is None
            if leaves_by_themselves:
                self.calendars.get(user_id, calendar_id)
            else:
                self.calendars.require_role(user_id, calendar_id, ROLES_THAT_MANAGE)
                self._require_shareable(calendar_id, role)
            if self.calendars.role_for(member_id, calendar_id) == "owner":
                raise CannotShare("The owner of a calendar can't be changed.")
            self._write(calendar_id, member_id, role)
            self.database.execute(
                "DELETE FROM share_requests WHERE asked_by = ? AND asked_of = ?", (member_id, user_id))

    def set_for_everyone(self, user_id, calendar_id, member_ids, role):
        """Gives all of these people a role, and those who sign in later too."""
        with self.database.transaction():
            for member_id in member_ids:
                if self.calendars.role_for(member_id, calendar_id) != "owner" and member_id != user_id:
                    self.set(user_id, calendar_id, member_id, role)
            self.calendars.require_role(user_id, calendar_id, ROLES_THAT_MANAGE)
            self._require_shareable(calendar_id, role)
            self.database.execute(
                "UPDATE calendars SET everyone_role = ? WHERE id = ?", (role, calendar_id))

    def welcome(self, user_id):
        """Gives a new person the calendars that are shared with everyone."""
        rows = self.database.rows("SELECT id, everyone_role FROM calendars WHERE everyone_role IS NOT NULL")
        for row in rows:
            self._write(row["id"], user_id, row["everyone_role"])

    def has_family_calendar(self):
        """Returns whether some calendar is shared with everyone."""
        return self.database.row("SELECT 1 FROM calendars WHERE everyone_role IS NOT NULL") is not None

    def ask(self, user_id, asked_id):
        """Asks someone to share a calendar."""
        with self.database.transaction():
            self.database.execute(
                "INSERT INTO share_requests (id, asked_by, asked_of, asked_at) VALUES (?, ?, ?, ?) "
                "ON CONFLICT DO NOTHING",
                ("r_" + secrets.token_hex(12), user_id, asked_id, int(time.time())))
            self.changes.add_person(asked_id)

    def list_requests(self, user_id):
        """Returns (request id, who asks) for each request to a person."""
        rows = self.database.rows(
            "SELECT id, asked_by, data FROM share_requests JOIN people ON user_id = asked_by "
            "WHERE asked_of = ? ORDER BY asked_at", (user_id,))
        return [(row["id"], Person(row["asked_by"], open_name(self.database, row["asked_by"], row["data"])))
                for row in rows]

    def decline(self, user_id, request_id):
        """Removes a request to a person."""
        with self.database.transaction():
            values = (request_id, user_id)
            if self.database.row("SELECT 1 FROM share_requests WHERE id = ? AND asked_of = ?", values) is None:
                raise NotFound()
            self.database.execute("DELETE FROM share_requests WHERE id = ? AND asked_of = ?", values)
            self.changes.add_person(user_id)

    def _find_everyone_role(self, calendar_id):
        """Returns the role for people who sign in later, or None."""
        return self.database.row("SELECT everyone_role FROM calendars WHERE id = ?", (calendar_id,))["everyone_role"]

    def _require_shareable(self, calendar_id, role):
        """Raises CannotShare when nobody could use such a role."""
        kind = self.database.row("SELECT kind FROM calendars WHERE id = ?", (calendar_id,))["kind"]
        if kind == "subscription" and role is not None and role not in SHARED_ROLES_OF_SUBSCRIPTIONS:
            raise CannotShare("Nobody can change the events of this calendar.")

    def _write(self, calendar_id, member_id, role):
        """Saves a role. The member's apps start again, because what they keep may
        be more than they may see now, or less."""
        if self.calendars.role_for(member_id, calendar_id) == role:
            return
        if role is None:
            self.database.execute(
                "DELETE FROM calendar_users WHERE calendar_id = ? AND user_id = ?", (calendar_id, member_id))
        elif self.calendars.role_for(member_id, calendar_id) is None:
            self.calendars.add_member(calendar_id, member_id, role)
        else:
            self.database.execute(
                "UPDATE calendar_users SET role = ? WHERE calendar_id = ? AND user_id = ?",
                (role, calendar_id, member_id))
        self.changes.add_person(member_id, starts_again=True)
