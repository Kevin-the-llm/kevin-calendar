"""Asks Kevin Tasks for a person's open tasks, to show them between the events.

Kevin Tasks runs in the same cluster. This service says with a shared secret that
it is one of Kevin's, and whose tasks it asks for. Nothing is kept here.
"""

import datetime
import http.client
import json
import urllib.error
import urllib.parse
import urllib.request

from .api.auth import check_service_url
from .logjson import log

PATH = "/v1/service/tasks"
MAX_ANSWER_BYTES = 4 * 1024 * 1024
# Short, because a person waits for the answer.
REQUEST_TIMEOUT_SECONDS = 5


class TasksDown(Exception):
    """Kevin Tasks can't be asked now. The calendar works without it."""


class KevinTasks:
    """Reads the tasks of one person at a time."""

    def __init__(self, url, secret, website, open_url):
        """`website` is where a browser opens Kevin Tasks, or None."""
        check_service_url(url, "KEVINCAL_TASKS_URL")
        self.url = url.rstrip("/")
        self.secret = secret
        self.website = website
        self._open_url = open_url

    def list_open(self, user_id, first_day, day_after):
        """Returns the open tasks from `first_day` until before `day_after`."""
        last_day = day_after - datetime.timedelta(days=1)
        query = urllib.parse.urlencode({"from": first_day.isoformat(), "to": last_day.isoformat()})
        answer = self._ask(f"{PATH}?{query}", user_id)
        try:
            return [_read_task(task) for task in answer["tasks"]]
        except (KeyError, TypeError, ValueError) as error:
            log("tasks_unreadable")
            raise TasksDown("Kevin Tasks sent something else") from error

    def _ask(self, path, user_id):
        """Makes a call for one person. Returns the JSON."""
        headers = {"X-MCP-Secret": self.secret, "X-User-Email": user_id.removeprefix("u_")}
        request = urllib.request.Request(self.url + path, headers=headers)
        try:
            with self._open_url(request, timeout=REQUEST_TIMEOUT_SECONDS) as response:
                return json.loads(response.read(MAX_ANSWER_BYTES))
        except urllib.error.HTTPError as error:
            with error:
                log("tasks_refused", status=error.code)
            raise TasksDown(f"Kevin Tasks answered {error.code}") from error
        except (OSError, ValueError, http.client.HTTPException) as error:
            log("tasks_down")
            raise TasksDown("Kevin Tasks can't be reached") from error


def _read_task(task):
    """Returns only what the calendar draws. Raises for a task that is something else."""
    # Written again, because the app only reads times like 09:30.
    date = datetime.date.fromisoformat(task["date"]).isoformat()
    time = None
    if task["time"] is not None:
        time = datetime.datetime.strptime(task["time"], "%H:%M").strftime("%H:%M")
    if not isinstance(task["id"], str) or not isinstance(task["title"], str):
        raise TypeError("a task needs an id and a title")
    return {"id": task["id"], "title": task["title"], "date": date, "time": time}
