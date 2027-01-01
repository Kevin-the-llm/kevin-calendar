"""The calls about guests, invitations and finding a time."""

import dataclasses

from ..access import ROLES_THAT_WRITE, sees_details
from ..kevin_mail import MailDown, MaybeSent
from . import validate
from .errors import ApiError

LONGEST_RANGE_IN_DAYS = 31


def describe_guests(request, role, event):
    """Returns the fields of an Event that are about its guests."""
    hidden = {"guests": [], "organizer": None, "my_answer": None, "is_reply_due": False, "guests_to_tell": 0}
    if not sees_details(role, event):
        return hidden
    event_id = event.series_id or event.id
    store = request.services.events.guests
    invitation = store.find_invitation(event_id)
    organizer = store.find_organizer(event_id)
    answer = {**hidden, "guests": [dataclasses.asdict(guest) for guest in store.list(event_id)]}
    if organizer is not None:
        is_me = invitation is not None and invitation.organizer_id == request.person.id
        answer["organizer"] = {**dataclasses.asdict(organizer), "is_me": is_me}
        if is_me:
            answer["guests_to_tell"] = request.services.invitations.guest_list.count_due(event_id)
    if invitation is not None and role in ROLES_THAT_WRITE:
        answer["my_answer"] = invitation.my_answer
        answer["is_reply_due"] = invitation.is_reply_due
    return answer


def post_invitations(request):
    """POST /v1/events/{id}/invitations"""
    guest_list = request.services.invitations.guest_list
    event_id = request.path_values["id"]
    try:
        guest_list.send(request.person, request.token, event_id)
    except MailDown as problem:
        raise ApiError(502, str(problem), code="not_sent") from None
    except MaybeSent:
        message = "Some invitations may have been sent already. Look in Sent in Kevin Email."
        raise ApiError(409, message, code="maybe_sent") from None
    return 200, {"guests_to_tell": guest_list.count_due(event_id)}


def post_answer(request):
    """POST /v1/events/{id}/answer"""
    answer, note = validate.invitation_answer(request.read_json())
    is_sent = request.services.invitations.answers.answer(
        request.person, request.token, request.path_values["id"], answer, note)
    return 200, {"is_sent": is_sent}


def get_contacts(request):
    """GET /v1/contacts"""
    kevin_mail = request.services.invitations.kevin_mail
    if kevin_mail is None:
        return 200, {"can_email": False, "contacts": []}
    try:
        contacts = kevin_mail.list_contacts(request.token)
    except MailDown:
        contacts = []
    return 200, {"can_email": True, "contacts": contacts}


def post_busy_times(request):
    """POST /v1/busy-times"""
    addresses, days, without_event_id = validate.busy_times_request(
        request.read_json(), LONGEST_RANGE_IN_DAYS)
    services = request.services
    time_zone = services.people.settings(request.person.id).time_zone
    people_by_address = {}
    for person in services.people.everyone():
        if services.auth.is_owner(person.id):
            people_by_address[person.id.removeprefix("u_")] = person
    answers = []
    for address in addresses:
        person = people_by_address.get(address)
        busy_times = []
        if person is not None:
            busy_times = services.busy_times.list(person.id, *days, time_zone, without_event_id)
        answers.append({
            "address": address,
            "is_known": person is not None,
            "busy": [dataclasses.asdict(busy_time) for busy_time in busy_times],
        })
    return 200, {"people": answers}


ROUTES = [
    ("POST", "/v1/events/{id}/invitations", post_invitations),
    ("POST", "/v1/events/{id}/answer", post_answer),
    ("GET", "/v1/contacts", get_contacts),
    ("POST", "/v1/busy-times", post_busy_times),
]
