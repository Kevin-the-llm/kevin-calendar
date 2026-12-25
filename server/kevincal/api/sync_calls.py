"""The calls that keep an app up to date."""

import collections
import contextlib
import dataclasses
import threading

from . import validate
from .auth import LoginCheckDown
from .errors import ApiError
from .event_calls import write_event
from .share_calls import describe_share_requests

LONGEST_RANGE_IN_DAYS = 1200
MOST_LIVE_CONNECTIONS_PER_PERSON = 10


def get_sync(request):
    """GET /v1/sync?cursor=&from=&to="""
    first_day, day_after = validate.day_range(request.query, LONGEST_RANGE_IN_DAYS)
    cursor = validate.optional_cursor(request.query)
    services = request.services
    user_id = request.person.id
    settings = services.people.settings(user_id)
    # Making a first calendar is a change too, so it comes before the cursor.
    services.calendars.list(user_id, settings.time_zone)
    # One transaction, so that nothing changes between the cursor and the lists.
    with services.database.transaction():
        event_ids = None
        if cursor is not None:
            event_ids = services.changes.list_events_since(user_id, cursor)
        changed_ids = event_ids or []
        instances = []
        if changed_ids:
            instances = services.events.instances.list(
                user_id, first_day.isoformat(), day_after.isoformat(), settings.time_zone, changed_ids)
        return 200, {
            "cursor": str(services.changes.latest()),
            "reset": event_ids is None,
            "settings": dataclasses.asdict(settings),
            "calendars": [
                dataclasses.asdict(calendar)
                for calendar in services.calendars.list(user_id, settings.time_zone)],
            "share_requests": describe_share_requests(request),
            "event_ids": changed_ids,
            "events": [
                write_event(request, event)
                for event in services.events.list_by_id(user_id, changed_ids)],
            "instances": instances,
        }


class LiveConnections:
    """Counts each person's live connections, so one can't use up all threads."""

    def __init__(self):
        self._lock = threading.Lock()
        self._count_by_person = collections.Counter()

    @contextlib.contextmanager
    def one_more(self, user_id):
        """Counts a connection as long as it is open."""
        with self._lock:
            if self._count_by_person[user_id] >= MOST_LIVE_CONNECTIONS_PER_PERSON:
                raise ApiError(503, "Too many live connections. Close the app somewhere else.")
            self._count_by_person[user_id] += 1
        try:
            yield
        finally:
            with self._lock:
                self._count_by_person[user_id] -= 1


def get_live(request):
    """GET /v1/live. Sends its own answer, until the app goes away."""
    services = request.services
    user_id = request.person.id
    seen = validate.last_event_id(request.headers.get("Last-Event-ID"))
    if seen is None:
        seen = services.changes.latest_for(user_id)
    with services.live_connections.one_more(user_id):
        request.start_event_stream()
        while _still_has_login(request):
            latest = services.changes.wait(user_id, seen, services.keepalive_seconds)
            if latest is None:
                request.wfile.write(b": still here\n\n")
                continue
            seen = latest
            request.wfile.write(f"id: {seen}\nevent: changed\ndata: {{}}\n\n".encode())


def _still_has_login(request):
    """Returns whether the login still counts. It ends when it is revoked."""
    try:
        return request.services.auth.person_for(request.token) is not None
    except LoginCheckDown:
        return True


LIVE_PATH = "/v1/live"

ROUTES = [
    ("GET", "/v1/sync", get_sync),
    ("GET", LIVE_PATH, get_live),
]
