"""The API's calls. Each function answers one, and ROUTES says which.

A call function takes the request and returns (status, JSON body).
"""

import dataclasses

from . import calendar_calls, event_calls, feed_calls, file_calls, sync_calls, validate, zone_calls
from .connection import describe_connection


def get_health(_request):
    """GET /v1/health"""
    return 200, {"ok": True}


def get_me(request):
    """GET /v1/me"""
    household = []
    for person in request.services.people.everyone():
        is_someone_else = person.id != request.person.id
        # Someone taken off the owners' list keeps their row, but is gone here.
        if is_someone_else and request.services.auth.is_owner(person.id):
            household.append(dataclasses.asdict(person))
    return 200, {"user": dataclasses.asdict(request.person), "household": household}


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
PATHS_WITHOUT_LOGIN = (HEALTH_PATH, feed_calls.FEED_PATH)

# (method, path template, call function)
ROUTES = [
    ("GET", HEALTH_PATH, get_health),
    ("GET", "/v1/me", get_me),
    ("GET", "/v1/connection", get_connection),
    ("GET", "/v1/settings", get_settings),
    ("PUT", "/v1/settings", put_settings),
    *calendar_calls.ROUTES,
    *event_calls.ROUTES,
    *feed_calls.ROUTES,
    *file_calls.ROUTES,
    *sync_calls.ROUTES,
    *zone_calls.ROUTES,
]
