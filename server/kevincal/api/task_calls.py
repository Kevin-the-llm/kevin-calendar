"""The calls for the person's tasks in Kevin Tasks."""

import uuid

from ..kevin_tasks import NoSuchTask, TasksDown
from . import validate
from .errors import ApiError, not_found, tasks_down

# Kevin Tasks answers at most this many days at once.
LONGEST_RANGE_IN_DAYS = 62

OFF = {"is_on": False, "website": None, "tasks": []}


def get_tasks(request):
    """GET /v1/tasks?from=&to="""
    first_day, day_after = validate.day_range(request.query, LONGEST_RANGE_IN_DAYS)
    kevin_tasks = request.services.kevin_tasks
    if kevin_tasks is None:
        return 200, OFF
    try:
        tasks = kevin_tasks.list_open(request.person.id, first_day, day_after)
    except (TasksDown, NoSuchTask):
        return 200, OFF
    return 200, {"is_on": True, "website": kevin_tasks.website, "tasks": tasks}


def post_task(request):
    """POST /v1/tasks"""
    fields = validate.new_task(request.read_json())
    try:
        task = _find_kevin_tasks(request).add(request.person.id, fields, _find_key(request))
    except TasksDown:
        raise tasks_down() from None
    except NoSuchTask:
        raise ApiError(404, "Open Kevin Tasks once, so that it knows you. Then try again.") from None
    return 201, task


def finish_task(request):
    """POST /v1/tasks/{id}/finish"""
    task_id = validate.task_id(request.path_values["id"])
    date = validate.task_date(request.read_json())
    try:
        finished_id = _find_kevin_tasks(request).finish(
            request.person.id, task_id, date, _find_key(request))
    except TasksDown:
        raise tasks_down() from None
    except NoSuchTask:
        raise ApiError(404, "This task isn't in Kevin Tasks any more.") from None
    return 200, {"finished_id": finished_id}


def reopen_task(request):
    """POST /v1/tasks/{id}/reopen"""
    finished_id = validate.task_id(request.path_values["id"])
    try:
        _find_kevin_tasks(request).reopen(request.person.id, finished_id, _find_key(request))
    except TasksDown:
        raise tasks_down() from None
    except NoSuchTask:
        raise ApiError(404, "This can only be undone in Kevin Tasks.") from None
    return 200, {"ok": True}


def _find_kevin_tasks(request):
    """Returns what asks Kevin Tasks. Stops the call when this home has none."""
    kevin_tasks = request.services.kevin_tasks
    if kevin_tasks is None:
        raise not_found()
    return kevin_tasks


def _find_key(request):
    """Returns the app's key for a write, which Kevin Tasks looks at."""
    key = validate.idempotency_key(request.headers.get("Idempotency-Key"))
    return key or str(uuid.uuid4())


ROUTES = [
    ("GET", "/v1/tasks", get_tasks),
    ("POST", "/v1/tasks", post_task),
    ("POST", "/v1/tasks/{id}/finish", finish_task),
    ("POST", "/v1/tasks/{id}/reopen", reopen_task),
]
