"""The calls about events."""

import dataclasses

from ..store.events import ChangedElsewhere, DeletedElsewhere
from . import validate
from .errors import ApiError

LONGEST_RANGE_IN_DAYS = 400


def get_instances(request):
    """GET /v1/instances?from=&to="""
    first_day, day_after = validate.day_range(request.query, LONGEST_RANGE_IN_DAYS)
    settings = request.services.people.settings(request.person.id)
    instances = request.services.events.list_instances(
        request.person.id, first_day.isoformat(), day_after.isoformat(), settings.time_zone)
    return 200, {"instances": instances}


def post_event(request):
    """POST /v1/events"""
    new_event = validate.new_event(request.read_json())
    event, is_new = request.services.events.create(request.person.id, new_event)
    return 201 if is_new else 200, dataclasses.asdict(event)


def get_event(request):
    """GET /v1/events/{id}"""
    event = request.services.events.get(request.person.id, request.path_values["id"])
    return 200, dataclasses.asdict(event)


def patch_event(request):
    """PATCH /v1/events/{id}"""
    base_revision, make_changed = validate.event_change(request.read_json())
    try:
        event = request.services.events.change(
            request.person.id, request.path_values["id"], base_revision, make_changed)
    except DeletedElsewhere as conflict:
        raise _conflict("This event was deleted elsewhere.", "deleted_elsewhere", conflict) from None
    except ChangedElsewhere as conflict:
        raise _conflict("This event was changed elsewhere.", "changed_elsewhere", conflict) from None
    return 200, dataclasses.asdict(event)


def _conflict(message, code, conflict):
    """Returns the Conflict of the API, with the event as it is now."""
    return ApiError(409, message, code=code, more_fields={"event": dataclasses.asdict(conflict.event)})


def delete_event(request):
    """DELETE /v1/events/{id}"""
    request.services.events.delete(request.person.id, request.path_values["id"])
    return 200, {"ok": True}


def restore_event(request):
    """POST /v1/events/{id}/restore"""
    event = request.services.events.restore(request.person.id, request.path_values["id"])
    return 200, dataclasses.asdict(event)


ROUTES = [
    ("GET", "/v1/instances", get_instances),
    ("POST", "/v1/events", post_event),
    ("GET", "/v1/events/{id}", get_event),
    ("PATCH", "/v1/events/{id}", patch_event),
    ("DELETE", "/v1/events/{id}", delete_event),
    ("POST", "/v1/events/{id}/restore", restore_event),
]
