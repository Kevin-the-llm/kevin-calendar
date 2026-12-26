"""The calls that bring in calendars from Google."""

import dataclasses
import re

from ..google import GoogleDown, GoogleRefused
from ..google.events import count_before, describe_calendar, find_uid_at, make_found_calendar
from . import validate
from .errors import bad_request, google_down, google_sign_in

# What a header can carry.
ACCESS_TOKEN = re.compile(r"[\x21-\x7e]{1,4096}")


def access_token(name, value):
    """The field must be a token that can go into a header."""
    if not isinstance(value, str) or not ACCESS_TOKEN.fullmatch(value):
        raise bad_request(f"{name} is not an access token")
    return value


ACCESS_CHECKS = {"access_token": access_token}

IMPORT_CHECKS = {
    "access_token": access_token,
    "google_calendar_id": validate.filled_text_up_to(1000),
    "calendar_id": validate.filled_text_up_to(100),
    "start_at_event": validate.text_up_to(2000),
}


def post_google_calendars(request):
    """POST /v1/google/calendars"""
    fields = validate.checked_fields(request.read_json(), ACCESS_CHECKS, required=("access_token",))
    entries = _ask_google(request.services.google.list_calendars, fields["access_token"])
    # Google's own order, but with the main calendar first.
    entries.sort(key=lambda entry: not entry.get("primary", False))
    calendars = []
    for entry in entries:
        calendar_id = request.services.google_links.find(request.person.id, entry["id"])
        calendars.append({**describe_calendar(entry), "calendar_id": calendar_id})
    return 200, {"calendars": calendars}


def post_google_import(request):
    """POST /v1/google/import"""
    fields = validate.checked_fields(
        request.read_json(), IMPORT_CHECKS, required=("access_token", "google_calendar_id", "calendar_id"))
    services = request.services
    user_id = request.person.id
    calendar_id = fields["calendar_id"]
    google_calendar_id = fields["google_calendar_id"]
    # Someone who may not write here gets their answer before Google is asked.
    services.calendars.require_writable(user_id, calendar_id)
    google_events = _ask_google(services.google.list_events, fields["access_token"], google_calendar_id)
    found_calendar = make_found_calendar(google_events)
    start_at = count_before(found_calendar, fields.get("start_at_event", ""))
    report = services.importer.run(user_id, [(found_calendar, calendar_id)], start_at)
    services.google_links.remember(user_id, google_calendar_id, calendar_id)
    next_event = find_uid_at(found_calendar, report.done)
    return 200, {**dataclasses.asdict(report), "next_event": next_event}


def _ask_google(ask, *arguments):
    """Calls the client, and turns its problems into answers for the app."""
    try:
        return ask(*arguments)
    except GoogleRefused:
        raise google_sign_in() from None
    except GoogleDown:
        raise google_down() from None


ROUTES = [
    ("POST", "/v1/google/calendars", post_google_calendars),
    ("POST", "/v1/google/import", post_google_import),
]
