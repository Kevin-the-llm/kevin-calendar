"""Where the events of subscriptions come from, and how the last try went."""

import dataclasses
import datetime
import time

from ..feeds.fetcher import PROBLEMS
from ..times import format_utc

SECONDS_IN_AN_HOUR = 60 * 60


@dataclasses.dataclass(frozen=True)
class Source:
    """Where a subscription's events are: at a url, or worked out as holidays.

    name is what the person sees. holidays has the fields of a HolidayChoice."""

    name: str
    url: str | None = None
    holidays: dict | None = None
    etag: str | None = None


class SubscriptionStore:
    """Reads and writes the subscriptions table."""

    def __init__(self, database, changes, clock=time.time):
        self.database = database
        self.changes = changes
        self.clock = clock

    def create(self, calendar_id, source, refresh_hours):
        """Lets a new calendar get its events from a source."""
        self.database.execute(
            "INSERT INTO subscriptions (calendar_id, refresh_hours, data) VALUES (?, ?, ?)",
            (calendar_id, refresh_hours, self._seal(calendar_id, source)))

    def find(self, calendar_id):
        """Returns (the calendar's owner, its Source), or None for one that has none."""
        row = self.database.row(
            "SELECT owner_id, subscriptions.data FROM subscriptions "
            "JOIN calendars ON calendars.id = calendar_id WHERE calendar_id = ?", (calendar_id,))
        if row is None:
            return None
        return row["owner_id"], _open_source(self.database, calendar_id, row["data"])

    def set_refresh_hours(self, calendar_id, hours):
        """Changes how often a subscription is read."""
        self.database.execute(
            "UPDATE subscriptions SET refresh_hours = ? WHERE calendar_id = ?", (hours, calendar_id))

    def list_due(self):
        """Returns the calendar id of each one that it is time to read.

        One with a problem is tried again after an hour."""
        rows = self.database.rows(
            "SELECT calendar_id FROM subscriptions "
            "WHERE tried_at IS NULL OR tried_at + :hour * "
            "CASE WHEN problem IS NULL THEN refresh_hours ELSE 1 END <= :now ORDER BY tried_at",
            {"hour": SECONDS_IN_AN_HOUR, "now": int(self.clock())})
        return [row["calendar_id"] for row in rows]

    def note_success(self, calendar_id, source):
        """Keeps that everything in the source is in the calendar now."""
        now = int(self.clock())
        with self.database.transaction():
            self.database.execute(
                "UPDATE subscriptions SET tried_at = ?, refreshed_at = ?, problem = NULL, data = ? "
                "WHERE calendar_id = ?", (now, now, self._seal(calendar_id, source), calendar_id))
            self.changes.add_calendar(calendar_id)

    def note_problem(self, calendar_id, kind):
        """Keeps why the source couldn't be read. The events stay as they were."""
        with self.database.transaction():
            self.database.execute(
                "UPDATE subscriptions SET tried_at = ?, problem = ? WHERE calendar_id = ?",
                (int(self.clock()), kind, calendar_id))
            self.changes.add_calendar(calendar_id)

    def _seal(self, calendar_id, source):
        """Encrypts a source. An address can be a secret."""
        return self.database.seal_json(dataclasses.asdict(source), _data_place(calendar_id))


def describe_subscription(database, row):
    """Returns the Subscription of the API for a row of calendars.SELECT_CALENDARS,
    or None for an own calendar."""
    if row["subscription_data"] is None:
        return None
    refreshed_at = None
    if row["refreshed_at"] is not None:
        refreshed_at = format_utc(datetime.datetime.fromtimestamp(row["refreshed_at"], datetime.UTC))
    problem = None
    if row["problem"] is not None:
        problem = PROBLEMS[row["problem"]]
    return {
        "source": _open_source(database, row["id"], row["subscription_data"]).name,
        "refresh_hours": row["refresh_hours"],
        "refreshed_at": refreshed_at,
        "problem": problem,
    }


def _open_source(database, calendar_id, sealed_source):
    """Decrypts a source."""
    return Source(**database.open_json(sealed_source, _data_place(calendar_id)))


def _data_place(calendar_id):
    """Returns where a subscription's sealed part lives."""
    return f"subscriptions:{calendar_id}:data"
