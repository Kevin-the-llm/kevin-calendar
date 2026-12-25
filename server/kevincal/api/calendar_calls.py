"""The calls about calendars."""

import dataclasses

from ..access import ROLES_THAT_MANAGE
from ..store.calendars import LastCalendar
from . import validate
from .errors import bad_request
from .share_calls import list_household


def get_calendars(request):
    """GET /v1/calendars"""
    settings = request.services.people.settings(request.person.id)
    calendars = request.services.calendars.list(request.person.id, settings.time_zone)
    return 200, {"calendars": [dataclasses.asdict(calendar) for calendar in calendars]}


def post_calendar(request):
    """POST /v1/calendars"""
    checks = {
        **validate.CALENDAR_CHECKS,
        "colour": validate.MY_CALENDAR_CHECKS["colour"],
        "for_household": validate.switch,
    }
    fields = validate.checked_fields(request.read_json(), checks, required=("name", "colour"))
    settings = request.services.people.settings(request.person.id)
    with request.services.database.transaction():
        calendar = request.services.calendars.create(
            request.person.id,
            name=fields["name"],
            description=fields.get("description", ""),
            time_zone=fields.get("time_zone", settings.time_zone),
            colour=fields["colour"])
        if fields.get("for_household"):
            household_ids = [person.id for person in list_household(request)]
            request.services.shares.set_for_everyone(
                request.person.id, calendar.id, household_ids, role="write")
    return 201, dataclasses.asdict(calendar)


def patch_calendar(request):
    """PATCH /v1/calendars/{id}"""
    body = request.read_json()
    changes = validate.checked_fields(body, validate.CALENDAR_CHECKS)
    refresh_hours = validate.checked_fields(body, validate.SUBSCRIPTION_CHECKS).get("refresh_hours")
    calendar_id = request.path_values["id"]
    with request.services.database.transaction():
        request.services.calendars.require_role(request.person.id, calendar_id, ROLES_THAT_MANAGE)
        if refresh_hours is not None:
            request.services.subscriptions.set_refresh_hours(calendar_id, refresh_hours)
        calendar = request.services.calendars.change(request.person.id, calendar_id, changes)
    return 200, dataclasses.asdict(calendar)


def put_my_calendar(request):
    """PUT /v1/calendars/{id}/mine"""
    changes = validate.checked_fields(request.read_json(), validate.MY_CALENDAR_CHECKS)
    calendar = request.services.calendars.change_mine(
        request.person.id, request.path_values["id"], changes)
    return 200, dataclasses.asdict(calendar)


def delete_calendar(request):
    """DELETE /v1/calendars/{id}"""
    try:
        request.services.calendars.delete(request.person.id, request.path_values["id"])
    except LastCalendar:
        raise bad_request("You need at least one calendar. Make another one first.") from None
    return 200, {"ok": True}


ROUTES = [
    ("GET", "/v1/calendars", get_calendars),
    ("POST", "/v1/calendars", post_calendar),
    ("PATCH", "/v1/calendars/{id}", patch_calendar),
    ("PUT", "/v1/calendars/{id}/mine", put_my_calendar),
    ("DELETE", "/v1/calendars/{id}", delete_calendar),
]
