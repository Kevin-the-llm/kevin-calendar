"""Talks to Kevin's inbox, the one door for what he reads by himself.

It is a part of kevin-server and runs in the same cluster. This service says with
a shared secret that it is one of Kevin's, and whose plans it sends.
"""

import http.client
import json
import urllib.error
import urllib.request

from ..api.auth import check_service_url
from ..logjson import log
from . import InboxDown, SharedLogin

SOURCE = "calendar"
MAX_ANSWER_BYTES = 64 * 1024
REQUEST_TIMEOUT_SECONDS = 10

# What the inbox answers when the person switched Kevin's memory off.
OFF = "off"

# Kevin's inbox will never take this item, so sending it again is no use.
REFUSED = "refused"


class Inbox:
    """Sends plans, and reads and changes the person's switch."""

    def __init__(self, url, secret, open_url):
        check_service_url(url, "KEVINCAL_INBOX_URL")
        self.url = url.rstrip("/")
        self.secret = secret
        self._open_url = open_url

    def send(self, user_id, item):
        """Sends one item. Returns what became of it, as one word."""
        status, answer = self._call("POST", "/api/items", user_id, {"source": SOURCE, **item})
        if status == 400:
            log("plan_refused")
            return REFUSED
        return _read(status, answer, "result", str)

    def is_on(self, user_id):
        """Returns whether Kevin may read the person's calendar."""
        status, answer = self._call("GET", "/api/switches", user_id)
        return _read(status, answer, SOURCE, bool)

    def switch(self, user_id, is_on):
        """Lets Kevin read the calendar or stops him. Returns how it is now."""
        status, answer = self._call("POST", "/api/switches", user_id, {"source": SOURCE, "on": is_on})
        if status == 403:
            raise SharedLogin()
        return _read(status, answer, SOURCE, bool)

    def _call(self, method, path, user_id, body=None):
        """Makes a call for one person. Returns the status and the JSON."""
        headers = {"X-MCP-Secret": self.secret, "X-User-Email": user_id.removeprefix("u_")}
        content = None
        if body is not None:
            content = json.dumps(body).encode()
            headers["Content-Type"] = "application/json"
        request = urllib.request.Request(self.url + path, content, headers, method=method)
        try:
            with self._open_url(request, timeout=REQUEST_TIMEOUT_SECONDS) as response:
                return response.status, json.loads(response.read(MAX_ANSWER_BYTES))
        except urllib.error.HTTPError as error:
            with error:
                return error.code, None
        except (OSError, ValueError, http.client.HTTPException) as error:
            raise InboxDown("the inbox can't be reached") from error


def _read(status, answer, name, wanted_type):
    """Returns one field of a good answer. Raises InboxDown for another one."""
    if status != 200 or not isinstance(answer, dict):
        raise InboxDown(f"the inbox answered {status}")
    value = answer.get(name)
    if not isinstance(value, wanted_type):
        raise InboxDown("the inbox sent something else")
    return value
