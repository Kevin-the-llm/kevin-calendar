"""Shows a person's open tasks from Kevin Tasks between the events, and changes them.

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


class TasksProblem(Exception):
    """Kevin Tasks didn't do what it was asked."""


class TasksDown(TasksProblem):
    """Kevin Tasks can't be asked now. The calendar works without it."""


class TaskMissing(TasksProblem):
    """The task is gone, or the person never used Kevin Tasks."""


class TaskRefused(TasksProblem):
    """Kevin Tasks said no. The message is written for the person."""


class KevinTasks:
    """Reads and changes the tasks of one person at a time.

    The key of a change goes along, so that Kevin Tasks does it once however often
    the app sends it."""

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
        return _read_answer(_read_tasks, answer)

    def add(self, user_id, fields, key):
        """Makes a task in the person's default list, and returns it."""
        answer = self._ask("POST", PATH, user_id, fields, key)
        return _read_answer(_read_task, answer)

    def move(self, user_id, task_id, fields, key):
        """Gives a task another date and time, and returns it."""
        answer = self._ask("PATCH", f"{PATH}/{task_id}", user_id, fields, key)
        return _read_answer(_read_task, answer)

    def finish(self, user_id, task_id, date, key):
        """Finishes a task that the app showed on a date. Returns the id for reopen()."""
        answer = self._ask("POST", f"{PATH}/{task_id}/complete", user_id, {"date": date}, key)
        return _read_answer(_read_finished_id, answer)

    def reopen(self, user_id, finished_id, key):
        """Undoes finish()."""
        self._ask("POST", f"{PATH}/{finished_id}/reopen", user_id, {}, key)

    def _ask(self, method, path, user_id, body=None, key=None):
        """Makes a call for one person. Returns the JSON."""
        headers = {"X-MCP-Secret": self.secret, "X-User-Email": user_id.removeprefix("u_")}
        if key is not None:
            headers["Idempotency-Key"] = key
        encoded_body = None
        if body is not None:
            headers["Content-Type"] = "application/json"
            encoded_body = json.dumps(body).encode()
        request = urllib.request.Request(
            self.url + path, data=encoded_body, headers=headers, method=method)
        try:
            with self._open_url(request, timeout=REQUEST_TIMEOUT_SECONDS) as response:
                return json.loads(response.read(MAX_ANSWER_BYTES))
        except urllib.error.HTTPError as error:
            log("tasks_refused", status=error.code)
            with error:
                raise _make_problem(error) from error
        except (OSError, ValueError, http.client.HTTPException) as error:
            log("tasks_down")
            raise TasksDown("Kevin Tasks can't be reached") from error


def _make_problem(error):
    """Returns the TasksProblem for an error that Kevin Tasks answered."""
    if error.code == 404:
        return TaskMissing()
    # 409 is for a change that doesn't fit, like one more task in a full list.
    if error.code not in (400, 409):
        return TasksDown(f"Kevin Tasks answered {error.code}")
    try:
        message = json.loads(error.read(MAX_ANSWER_BYTES))["error"]
    except (OSError, ValueError, KeyError, TypeError, http.client.HTTPException):
        return TasksDown(f"Kevin Tasks answered {error.code} without a reason")
    return TaskRefused(message)


def _read_answer(read, answer):
    """Returns what `read` finds in an answer. Raises TasksDown for something else."""
    try:
        return read(answer)
    except (KeyError, IndexError, TypeError, ValueError) as error:
        log("tasks_unreadable")
        raise TasksDown("Kevin Tasks sent something else") from error


def _read_tasks(answer):
    """Returns the tasks of a list."""
    return [_read_task(task) for task in answer["tasks"]]


def _read_finished_id(answer):
    """Returns the id of the finished task. A repeating one leaves a finished copy,
    which comes first."""
    finished_id = answer["tasks"][0]["id"]
    if not isinstance(finished_id, str):
        raise TypeError("a task needs an id")
    return finished_id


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
