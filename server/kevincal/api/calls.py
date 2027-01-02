"""The API's calls. Each function answers one, and ROUTES says which.

A call function takes the request and returns (status, JSON body).
"""

import dataclasses

from . import (
    app_password_calls,
    calendar_calls,
    dav_calls,
    debug_calls,
    event_calls,
    feed_calls,
    file_calls,
    google_calls,
    guest_calls,
    kevin_calls,
    service_calls,
    share_calls,
    sync_calls,
    task_calls,
    trash_calls,
    validate,
    zone_calls,
)
from .connection import describe_connection
from .share_calls import list_household


def get_health(_request):
    """GET /v1/health"""
    return 200, {"ok": True}


def get_me(request):
    """GET /v1/me"""
    household = [dataclasses.asdict(person) for person in list_household(request)]
    return 200, {
        "user": dataclasses.asdict(request.person),
        "household": household,
        "offers_family": _offers_family(request),
        "google_client_id": _google_client_id(request),
        "video_call_site": request.services.video_call_site,
    }


def _google_client_id(request):
    """Returns the ID that the phone needs for an import from Google, or None."""
    google_access = request.services.google_access
    return None if google_access is None else google_access.client_id


def _offers_family(request):
    """Returns whether to offer the person a calendar for everyone at home."""
    services = request.services
    is_first = services.people.everyone()[0].id == request.person.id
    if not is_first or services.shares.has_family_calendar():
        return False
    return not services.people.settings(request.person.id).declined_family


def get_connection(request):
    """GET /v1/connection"""
    connection = describe_connection(
        request.headers.get("X-SSL-Curve", ""),
        request.headers.get("X-Real-IP", ""),
        request.services.vpn_networks)
    return 200, connection


def get_settings(request):
    """GET /v1/settings"""
    settings = request.services.people.settings(request.person.id)
    return 200, dataclasses.asdict(settings)


def put_settings(request):
    """PUT /v1/settings"""
    changes = validate.settings_change(request.read_json())
    settings = request.services.people.change_settings(request.person.id, changes)
    return 200, dataclasses.asdict(settings)


HEALTH_PATH = "/v1/health"
# service_calls.py looks at a secret instead.
PATHS_WITHOUT_LOGIN = (
    HEALTH_PATH, feed_calls.FEED_PATH, *service_calls.PATHS, dav_calls.WELL_KNOWN_PATH)

# (method, path template, call function)
ROUTES = [
    ("GET", HEALTH_PATH, get_health),
    ("GET", "/v1/me", get_me),
    ("GET", "/v1/connection", get_connection),
    ("GET", "/v1/settings", get_settings),
    ("PUT", "/v1/settings", put_settings),
    *app_password_calls.ROUTES,
    *calendar_calls.ROUTES,
    *dav_calls.ROUTES,
    *event_calls.ROUTES,
    *feed_calls.ROUTES,
    *file_calls.ROUTES,
    *google_calls.ROUTES,
    *guest_calls.ROUTES,
    *kevin_calls.ROUTES,
    *debug_calls.ROUTES,
    *service_calls.ROUTES,
    *share_calls.ROUTES,
    *sync_calls.ROUTES,
    *task_calls.ROUTES,
    *trash_calls.ROUTES,
    *zone_calls.ROUTES,
]
