"""The call for the person's tasks from Kevin Tasks."""

from ..kevin_tasks import TasksDown
from . import validate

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
    except TasksDown:
        return 200, OFF
    return 200, {"is_on": True, "website": kevin_tasks.website, "tasks": tasks}


ROUTES = [
    ("GET", "/v1/tasks", get_tasks),
]
