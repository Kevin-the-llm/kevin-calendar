"""The calls about events."""

import dataclasses

from ..store.events import ChangedElsewhere, DeletedElsewhere, WholeSeriesOnly
from . import validate
from .errors import ApiError

LONGEST_RANGE_IN_DAYS = 400


def get_instances(request):
    """GET /v1/instances?from=&to="""
    first_day, day_after = validate.day_range(request.query, LONGEST_RANGE_IN_DAYS)
    settings = request.services.people.settings(request.person.id)
    instances = request.services.events.instances.list(
        request.person.id, first_day.isoformat(), day_after.isoformat(), settings.time_zone)
    return 200, {"instances": instances}


def post_event(request):
    """POST /v1/events"""
    new_event = validate.new_event(request.read_json())
    event, is_new = request.services.events.create(request.person.id, new_event)
    return 201 if is_new else 200, _write_event(event)


def get_event(request):
    """GET /v1/events/{id}"""
    event_id = request.path_values["id"]
    _scope, recurrence_id = validate.occurrence_query(request.query)
    if recurrence_id is None:
        event = request.services.events.get(request.person.id, event_id)
    else:
        event = request.services.series.get_occurrence(request.person.id, event_id, recurrence_id)
    return 200, _write_event(event)


def patch_event(request):
    """PATCH /v1/events/{id}"""
    base_revision, make_changed = validate.event_change(request.read_json())
    scope, recurrence_id = validate.occurrence_query(request.query)
    try:
        event = request.services.series.change(
            request.person.id, request.path_values["id"], base_revision, make_changed, scope, recurrence_id)
    except WholeSeriesOnly:
        message = "One occurrence can't repeat by itself or move to another calendar."
        raise ApiError(400, message) from None
    except DeletedElsewhere as conflict:
        raise _conflict("This event was deleted elsewhere.", "deleted_elsewhere", conflict) from None
    except ChangedElsewhere as conflict:
        raise _conflict("This event was changed elsewhere.", "changed_elsewhere", conflict) from None
    return 200, _write_event(event)


def _conflict(message, code, conflict):
    """Returns the Conflict of the API, with the event as it is now."""
    return ApiError(409, message, code=code, more_fields={"event": _write_event(conflict.event)})


def delete_event(request):
    """DELETE /v1/events/{id}"""
    scope, recurrence_id = validate.occurrence_query(request.query)
    request.services.series.delete(
        request.person.id, request.path_values["id"], scope, recurrence_id)
    return 200, {"ok": True}


def restore_event(request):
    """POST /v1/events/{id}/restore"""
    event_id = request.path_values["id"]
    _scope, recurrence_id = validate.occurrence_query(request.query)
    if recurrence_id is None:
        event = request.services.events.restore(request.person.id, event_id)
    else:
        event = request.services.series.restore_occurrence(request.person.id, event_id, recurrence_id)
    return 200, _write_event(event)


def _write_event(event):
    """Returns an Event of the API."""
    answer = dataclasses.asdict(event)
    del answer["exdates"]
    return answer


ROUTES = [
    ("GET", "/v1/instances", get_instances),
    ("POST", "/v1/events", post_event),
    ("GET", "/v1/events/{id}", get_event),
    ("PATCH", "/v1/events/{id}", patch_event),
    ("DELETE", "/v1/events/{id}", delete_event),
    ("POST", "/v1/events/{id}/restore", restore_event),
]
