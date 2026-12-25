"""The calls about sharing calendars in the household."""

import dataclasses

from ..access import SHARED_ROLES
from ..store.shares import CannotShare
from . import validate
from .errors import bad_request

EVERYONE = "everyone"

check_shared_role = validate.one_of(SHARED_ROLES)


def optional_role(name, value):
    """The field must be a role that can be given to someone, or null."""
    return None if value is None else check_shared_role(name, value)


check_person_id = validate.filled_text_up_to(500)

SHARE_CHECKS = {"user_id": check_person_id, "role": optional_role}


def list_household(request):
    """Returns the other people who may use the calendar and have signed in."""
    household = []
    for person in request.services.people.everyone():
        is_someone_else = person.id != request.person.id
        # Someone taken off the owners' list keeps their row, but is gone here.
        if is_someone_else and request.services.auth.is_owner(person.id):
            household.append(person)
    return household


def get_shares(request):
    """GET /v1/calendars/{id}/shares"""
    return 200, _describe_shares(request, request.path_values["id"])


def put_share(request):
    """PUT /v1/calendars/{id}/shares"""
    fields = validate.checked_fields(request.read_json(), SHARE_CHECKS, required=("user_id", "role"))
    calendar_id = request.path_values["id"]
    member_id, role = fields["user_id"], fields["role"]
    user_id = request.person.id
    household_ids = [person.id for person in list_household(request)]
    shares = request.services.shares
    try:
        if member_id == EVERYONE:
            shares.set_for_everyone(user_id, calendar_id, household_ids, role)
        elif role is None or member_id in household_ids:
            shares.set(user_id, calendar_id, member_id, role)
        else:
            raise bad_request("There is nobody like that in your household.")
    except CannotShare as problem:
        raise bad_request(str(problem)) from None
    if member_id == user_id:
        return 200, {"shares": [], "everyone": None}
    return 200, _describe_shares(request, calendar_id)


def _describe_shares(request, calendar_id):
    """Returns the Shares of the API."""
    shares, everyone_role = request.services.shares.list(request.person.id, calendar_id)
    described_shares = []
    for person, role in shares:
        described_shares.append({"person": dataclasses.asdict(person), "role": role})
    return {"shares": described_shares, "everyone": everyone_role}


def post_share_request(request):
    """POST /v1/share-requests"""
    fields = validate.checked_fields(request.read_json(), {"user_id": check_person_id}, required=("user_id",))
    if fields["user_id"] not in [person.id for person in list_household(request)]:
        raise bad_request("There is nobody like that in your household.")
    request.services.shares.ask(request.person.id, fields["user_id"])
    return 200, {"ok": True}


def delete_share_request(request):
    """DELETE /v1/share-requests/{id}"""
    request.services.shares.decline(request.person.id, request.path_values["id"])
    return 200, {"ok": True}


def describe_share_requests(request):
    """Returns the ShareRequests of the API to the person who calls."""
    described_requests = []
    for request_id, person in request.services.shares.list_requests(request.person.id):
        described_requests.append({"id": request_id, "person": dataclasses.asdict(person)})
    return described_requests


ROUTES = [
    ("GET", "/v1/calendars/{id}/shares", get_shares),
    ("PUT", "/v1/calendars/{id}/shares", put_share),
    ("POST", "/v1/share-requests", post_share_request),
    ("DELETE", "/v1/share-requests/{id}", delete_share_request),
]
