"""The calls about events."""

import dataclasses
import datetime

from ..access import hide_details, sees_details
from ..store.calendars import NotFound
from ..store.events import ChangedElsewhere, DeletedElsewhere, WholeSeriesOnly
from ..store.guests import NotTheOrganizer
from . import validate
from .errors import ApiError, bad_request, not_the_organizer
from .guest_calls import describe_guests

LONGEST_RANGE_IN_DAYS = 400
MOST_FOUND = 100


def get_instances(request):
    """GET /v1/instances?from=&to="""
    first_day, day_after = validate.day_range(request.query, LONGEST_RANGE_IN_DAYS)
    settings = request.services.people.settings(request.person.id)
    instances = request.services.events.instances.list(
        request.person.id, first_day.isoformat(), day_after.isoformat(), settings.time_zone)
    return 200, {"instances": instances}


def get_search(request):
    """GET /v1/search?q=&from=&to=&calendar="""
    words, days, calendar_id = validate.search_query(request.query)
    services = request.services
    user_id = request.person.id
    event_ids = services.events.search(user_id, words, calendar_id)
    upcoming, earlier = services.events.instances.list_nearest(
        user_id, event_ids, datetime.datetime.now(datetime.UTC), days,
        services.people.settings(user_id).time_zone, MOST_FOUND)
    return 200, {"upcoming": upcoming, "earlier": earlier}


def post_event(request):
    """POST /v1/events"""
    body = _without_gone_files(request, request.read_json())
    new_event = validate.new_event(body)
    own_reminders = validate.my_event_change(body).get("reminders")
    events = request.services.events
    with request.services.database.transaction():
        event, is_new = events.create(request.person.id, new_event)
        if is_new and own_reminders is not None:
            events.reminders.set(request.person.id, event.id, own_reminders)
        if is_new:
            _set_guests(request, event, body)
    return 201 if is_new else 200, write_event(request, event)


def get_event(request):
    """GET /v1/events/{id}"""
    event_id = request.path_values["id"]
    _scope, recurrence_id = validate.occurrence_query(request.query)
    if recurrence_id is None:
        event = request.services.events.get(request.person.id, event_id)
    else:
        event = request.services.series.get_occurrence(request.person.id, event_id, recurrence_id)
    return 200, write_event(request, event)


def patch_event(request):
    """PATCH /v1/events/{id}"""
    body = _without_gone_files(request, request.read_json())
    base_revision, make_changed = validate.event_change(body)
    scope, recurrence_id = validate.occurrence_query(request.query)
    try:
        with request.services.database.transaction():
            event = request.services.series.change(
                request.person.id, request.path_values["id"], base_revision, make_changed,
                scope, recurrence_id, validate.my_event_change(body))
            _set_guests(request, event, body)
    except WholeSeriesOnly:
        message = "One occurrence can't change like that. Change all of them."
        raise ApiError(400, message) from None
    except DeletedElsewhere as conflict:
        raise _conflict(request, "This event was deleted elsewhere.", "deleted_elsewhere", conflict) from None
    except ChangedElsewhere as conflict:
        raise _conflict(request, "This event was changed elsewhere.", "changed_elsewhere", conflict) from None
    return 200, write_event(request, event)


def _without_gone_files(request, body):
    """Returns the body without the attached files that the store no longer has.

    A phone can send a change days later. Refusing it then would lose all of it."""
    file_ids = validate.attached_file_ids(body)
    if not file_ids:
        return body
    files = request.services.files
    present_ids = files.list_present(file_ids)
    try:
        files.require_readable(request.person.id, present_ids)
    except NotFound:
        raise bad_request("You may not attach this file.") from None
    present_attachments = []
    for attachment in body["attachments"]:
        if attachment["id"] in present_ids:
            present_attachments.append(attachment)
    return {**body, "attachments": present_attachments}


def _set_guests(request, event, body):
    """Saves the guests in a body, if it has them. They are those of the whole
    series."""
    guests = validate.guest_change(body)
    if guests is None:
        return
    events = request.services.events
    events.require_changeable(request.person.id, event)
    event_id = event.series_id or event.id
    if not guests and not events.guests.list(event_id):
        return
    try:
        events.guests.set(request.person, event_id, guests)
    except NotTheOrganizer:
        raise not_the_organizer() from None


def _conflict(request, message, code, conflict):
    """Returns the Conflict of the API, with the event as it is now."""
    return ApiError(409, message, code=code, more_fields={"event": write_event(request, conflict.event)})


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
    return 200, write_event(request, event)


def write_event(request, event):
    """Returns an Event of the API, as the person who asks sees it."""
    role = request.services.calendars.role_for(request.person.id, event.calendar_id)
    answer = dataclasses.asdict(hide_details(role, event))
    answer["details_hidden"] = not sees_details(role, event)
    del answer["exdates"]
    del answer["rdates"]
    answer.update(describe_guests(request, role, event))
    answer["reminders"] = request.services.events.reminders.get(request.person.id, event)
    return answer


ROUTES = [
    ("GET", "/v1/instances", get_instances),
    ("GET", "/v1/search", get_search),
    ("POST", "/v1/events", post_event),
    ("GET", "/v1/events/{id}", get_event),
    ("PATCH", "/v1/events/{id}", patch_event),
    ("DELETE", "/v1/events/{id}", delete_event),
    ("POST", "/v1/events/{id}/restore", restore_event),
]
