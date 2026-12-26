"""Asks the Google Calendar API. It only ever reads.

The access token belongs to one call of the app. It is not kept, and no error or
log line holds it.
"""

import http.client
import json
import time
import urllib.error
import urllib.parse
import urllib.request

from ..store.calendars import NotFound
from . import GoogleDown, GoogleRefused

API_URL = "https://www.googleapis.com/calendar/v3"
MOST_ANSWER_BYTES = 50 * 1024 * 1024
MOST_EVENTS = 100_000
REQUEST_TIMEOUT_SECONDS = 15

# With the seconds of the importer, this stays under the minute a proxy waits.
MOST_SECONDS = 30

EVENTS_PER_PAGE = 2500
CALENDARS_PER_PAGE = 250

# Google answers 403 to too many requests as well as to a missing permission.
REASONS_TO_WAIT = ("rateLimitExceeded", "userRateLimitExceeded", "quotaExceeded")


class GoogleCalendarClient:
    """Reads calendars and events. open_url must not follow redirects, because a
    redirect would take the token along."""

    def __init__(self, open_url, clock=time.monotonic):
        self._open_url = open_url
        self._clock = clock

    def list_calendars(self, access_token):
        """Returns Google's entries for the calendars that the person can change."""
        query = {"minAccessRole": "writer", "maxResults": CALENDARS_PER_PAGE}
        return self._list_all("/users/me/calendarList", query, access_token)

    def list_events(self, access_token, google_calendar_id):
        """Returns Google's events of a calendar. A series is one of them, and so is
        each occurrence that was changed or deleted."""
        path = f"/calendars/{urllib.parse.quote(google_calendar_id, safe='')}/events"
        query = {"singleEvents": "false", "showDeleted": "false", "maxResults": EVENTS_PER_PAGE}
        return self._list_all(path, query, access_token)

    def _list_all(self, path, query, access_token):
        """Returns the items of every page of a list."""
        give_up_at = self._clock() + MOST_SECONDS
        items = []
        page_token = None
        while True:
            page_query = dict(query)
            if page_token is not None:
                page_query["pageToken"] = page_token
            seconds_left = give_up_at - self._clock()
            if len(items) > MOST_EVENTS or seconds_left <= 0:
                raise GoogleDown()
            url = f"{API_URL}{path}?{urllib.parse.urlencode(page_query)}"
            page = self._read(url, access_token, min(seconds_left, REQUEST_TIMEOUT_SECONDS))
            items += page.get("items", [])
            page_token = page.get("nextPageToken")
            if page_token is None:
                return items

    def _read(self, url, access_token, timeout):
        """Returns the JSON object at an address."""
        request = urllib.request.Request(url, headers={"Authorization": f"Bearer {access_token}"})
        try:
            with self._open_url(request, timeout=timeout) as response:
                content = response.read(MOST_ANSWER_BYTES + 1)
        except urllib.error.HTTPError as error:
            with error:
                raise _explain(error) from None
        except (OSError, http.client.HTTPException):
            raise GoogleDown() from None
        if len(content) > MOST_ANSWER_BYTES:
            raise GoogleDown()
        try:
            answer = json.loads(content)
        except ValueError:
            raise GoogleDown() from None
        if not isinstance(answer, dict):
            raise GoogleDown()
        return answer


def _explain(error):
    """Returns the exception for an HTTP error of Google."""
    if error.code == 401:
        return GoogleRefused()
    if error.code == 403 and not _is_too_many_requests(error):
        return GoogleRefused()
    if error.code == 404:
        return NotFound()
    return GoogleDown()


def _is_too_many_requests(error):
    """Returns whether a 403 only means that we should wait."""
    try:
        reasons = json.loads(error.read(MOST_ANSWER_BYTES))["error"]["errors"]
        return any(reason["reason"] in REASONS_TO_WAIT for reason in reasons)
    except (OSError, http.client.HTTPException, ValueError, KeyError, TypeError):
        return False
