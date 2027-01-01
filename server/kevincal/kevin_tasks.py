"""Asks Kevin Tasks for a person's open tasks, and adds and finishes them there.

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
# What reading an answer of another shape raises.
UNREADABLE = (KeyError, TypeError, ValueError)


class TasksDown(Exception):
    """Kevin Tasks can't be asked now. The calendar works without it."""


class NoSuchTask(Exception):
    """Kevin Tasks doesn't have the task, or doesn't know the person."""


class KevinTasks:
    """Reads and changes the tasks of one person at a time.

    key names a change, so that Kevin Tasks does it once however often it is sent."""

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
        answer = self._ask("GET", f"{PATH}?{query}", user_id)
        try:
            return [_read_task(task) for task in answer["tasks"]]
        except UNREADABLE as error:
            raise _unreadable() from error

    def add(self, user_id, fields, key):
        """Makes a task in the person's default list. Returns what the calendar draws."""
        answer = self._ask("POST", PATH, user_id, fields, key)
        try:
            return _read_task(answer)
        except UNREADABLE as error:
            raise _unreadable() from error

    def finish(self, user_id, task_id, date, key):
        """Finishes a task on the date that the person saw. Returns the id to reopen.

        For a repeating task that is a finished copy, which comes first."""
        answer = self._ask("POST", f"{PATH}/{task_id}/complete", user_id, {"date": date}, key)
        try:
            return answer["tasks"][0]["id"]
        except (*UNREADABLE, IndexError) as error:
            raise _unreadable() from error

    def reopen(self, user_id, finished_id, key):
        """Undoes finish()."""
        self._ask("POST", f"{PATH}/{finished_id}/reopen", user_id, {}, key)

    def _ask(self, method, path, user_id, body=None, key=None):
        """Makes a call for one person. Returns the JSON."""
        headers = {"X-MCP-Secret": self.secret, "X-User-Email": user_id.removeprefix("u_")}
        content = None
        if body is not None:
            headers["Content-Type"] = "application/json"
            headers["Idempotency-Key"] = key
            content = json.dumps(body).encode()
        request = urllib.request.Request(self.url + path, content, headers, method=method)
        try:
            with self._open_url(request, timeout=REQUEST_TIMEOUT_SECONDS) as response:
                return json.loads(response.read(MAX_ANSWER_BYTES))
        except urllib.error.HTTPError as error:
            with error:
                log("tasks_refused", status=error.code)
            if error.code == 404:
                raise NoSuchTask() from error
            raise TasksDown(f"Kevin Tasks answered {error.code}") from error
        except (OSError, ValueError, http.client.HTTPException) as error:
            log("tasks_down")
            raise TasksDown("Kevin Tasks can't be reached") from error


def _unreadable():
    """Returns the error for an answer that is something else."""
    log("tasks_unreadable")
    return TasksDown("Kevin Tasks sent something else")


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
