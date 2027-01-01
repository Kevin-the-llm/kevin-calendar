"""The calls for the person's tasks from Kevin Tasks."""

import contextlib

from ..kevin_tasks import TaskMissing, TaskRefused, TasksDown, TasksProblem
from . import validate
from .errors import bad_request, no_such_task, tasks_down, tasks_not_used

# Kevin Tasks answers at most this many days at once.
LONGEST_RANGE_IN_DAYS = 62

OFF = {"is_on": False, "can_change": False, "website": None, "tasks": []}


def get_tasks(request):
    """GET /v1/tasks?from=&to="""
    first_day, day_after = validate.day_range(request.query, LONGEST_RANGE_IN_DAYS)
    kevin_tasks = request.services.kevin_tasks
    if kevin_tasks is None:
        return 200, OFF
    try:
        tasks = kevin_tasks.list_open(request.person.id, first_day, day_after)
    except TasksProblem:
        return 200, OFF
    # Apps hide their buttons for a server from before there was can_change.
    return 200, {
        "is_on": True, "can_change": True, "website": kevin_tasks.website, "tasks": tasks}


@contextlib.contextmanager
def _told_to_the_person(when_missing=no_such_task):
    """Turns what goes wrong at Kevin Tasks into an answer for the app."""
    try:
        yield
    except TaskMissing:
        raise when_missing() from None
    except TaskRefused as refusal:
        raise bad_request(str(refusal)) from None
    except TasksDown:
        raise tasks_down() from None


def _find_kevin_tasks(request):
    """Returns what changes tasks. Stops the call in a home without Kevin Tasks."""
    kevin_tasks = request.services.kevin_tasks
    if kevin_tasks is None:
        raise no_such_task()
    return kevin_tasks


def _read_key(request):
    """Returns the key that Kevin Tasks needs to do a change only once."""
    key = validate.idempotency_key(request.headers.get("Idempotency-Key"))
    if key is None:
        raise bad_request("send an Idempotency-Key")
    return key


def post_task(request):
    """POST /v1/tasks"""
    kevin_tasks = _find_kevin_tasks(request)
    fields = validate.new_task(request.read_json())
    key = _read_key(request)
    with _told_to_the_person(when_missing=tasks_not_used):
        task = kevin_tasks.add(request.person.id, fields, key)
    return 201, task


def patch_task(request):
    """PATCH /v1/tasks/{id}"""
    kevin_tasks = _find_kevin_tasks(request)
    task_id = validate.event_id("id", request.path_values["id"])
    fields = validate.task_move(request.read_json())
    key = _read_key(request)
    with _told_to_the_person():
        task = kevin_tasks.move(request.person.id, task_id, fields, key)
    return 200, task


def finish_task(request):
    """POST /v1/tasks/{id}/finish"""
    kevin_tasks = _find_kevin_tasks(request)
    task_id = validate.event_id("id", request.path_values["id"])
    date = validate.shown_date(request.read_json())
    key = _read_key(request)
    with _told_to_the_person():
        finished_id = kevin_tasks.finish(request.person.id, task_id, date, key)
    return 200, {"finished_id": finished_id}


def reopen_task(request):
    """POST /v1/tasks/{id}/reopen"""
    kevin_tasks = _find_kevin_tasks(request)
    finished_id = validate.event_id("id", request.path_values["id"])
    key = _read_key(request)
    with _told_to_the_person():
        kevin_tasks.reopen(request.person.id, finished_id, key)
    return 200, {}


ROUTES = [
    ("GET", "/v1/tasks", get_tasks),
    ("POST", "/v1/tasks", post_task),
    ("PATCH", "/v1/tasks/{id}", patch_task),
    ("POST", "/v1/tasks/{id}/finish", finish_task),
    ("POST", "/v1/tasks/{id}/reopen", reopen_task),
]
