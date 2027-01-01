"""The call for Kevin's other services in the cluster. No app makes it."""

import hmac

from ..ical.reader import CannotRead
from ..invitations.receiving import Delivery
from ..memory import InboxDown
from ..memory.reporter import ACCESS_ON
from . import validate
from .auth import user_id_for
from .errors import ApiError, kevin_busy, not_found, sign_in_again

PLANS_PATH = "/v1/service/plans"
SEARCH_PATH = "/v1/service/search"
RECEIVE_PATH = "/v1/service/invitations"
LOOK_PATH = "/v1/service/invitations/look"
ANSWER_PATH = "/v1/service/invitations/answer"
PATHS = (PLANS_PATH, SEARCH_PATH, RECEIVE_PATH, LOOK_PATH, ANSWER_PATH)


def get_plans(request):
    """GET /v1/service/plans"""
    reporter, user_id = _find_reporter_and_person(request)
    day = validate.one_day(request.query)
    try:
        access = reporter.find_access(user_id)
        plans = reporter.list_day(user_id, day) if access == ACCESS_ON else []
    except InboxDown:
        raise kevin_busy() from None
    return 200, {"access": access, "plans": plans}


def get_search(request):
    """GET /v1/service/search"""
    reporter, user_id = _find_reporter_and_person(request)
    words, _days, _calendar_id = validate.search_query(request.query)
    try:
        access = reporter.find_access(user_id)
        plans = reporter.find_by_words(user_id, words) if access == ACCESS_ON else []
    except InboxDown:
        raise kevin_busy() from None
    return 200, {"access": access, "plans": plans}


def _find_reporter_and_person(request):
    """Returns the reporter and the id of the person whom the service names."""
    reporter = request.services.plan_reporter
    if reporter.inbox is None:
        raise not_found()
    _require_secret(request, reporter.inbox.secret)
    return reporter, user_id_for(request.headers.get("X-User-Email", ""))


def post_invitation(request):
    """POST /v1/service/invitations. Kevin Email found it in new mail."""
    person = _find_person(request)
    fields = validate.mail_message(request.read_json())
    # A stranger's invitation waits in the mail until the person answers it.
    may_add = fields["is_verified"] and fields["is_known_sender"]
    did, _event_id = _receive(request, person, fields, may_add)
    return 200, {"did": did}


def post_look(request):
    """POST /v1/service/invitations/look. Changes nothing."""
    person = _find_person(request)
    fields = validate.mail_message(request.read_json())
    services = request.services
    try:
        return 200, services.invitations.received.look(person.id, fields["ics"])
    except CannotRead as problem:
        raise ApiError(422, str(problem), code="not_an_invitation") from None


def post_service_answer(request):
    """POST /v1/service/invitations/answer. Kevin Email sends what this returns."""
    person = _find_person(request)
    body = request.read_json()
    fields = validate.mail_message(body)
    answer, note = validate.invitation_answer(body)
    _did, event_id = _receive(request, person, fields, may_add=True)
    if event_id is None:
        raise ApiError(422, "This invitation can't be answered.", code="not_an_invitation")
    answers = request.services.invitations.answers
    mail = answers.keep(person, event_id, answer, note)
    # Kevin Email says so when the person's mail server refuses it.
    answers.note_sent(event_id)
    return 200, {
        "to": [{"email": guest.address, "name": guest.name} for guest in mail.to],
        "subject": mail.subject,
        "body_text": mail.text,
        "calendar": {"method": mail.method, "ics": mail.ics},
    }


def _receive(request, person, fields, may_add):
    """Applies a message. Returns (what it did, event id or None)."""
    delivery = Delivery(
        fields["sender"].strip().lower(), fields["my_address"], fields["is_verified"], may_add)
    try:
        return request.services.invitations.received.receive(person.id, fields["ics"], delivery)
    except CannotRead as problem:
        raise ApiError(422, str(problem), code="not_an_invitation") from None


def _find_person(request):
    """Returns whose mail it is. Stops a call that is not from Kevin Email."""
    secret = request.services.service_secret
    if not secret:
        raise not_found()
    _require_secret(request, secret)
    user_id = user_id_for(request.headers.get("X-User-Email", ""))
    for person in request.services.people.everyone():
        if person.id == user_id and request.services.auth.is_owner(user_id):
            return person
    # Someone who never opened the calendar has none to put it in.
    raise not_found()


def _require_secret(request, secret):
    """Stops the call unless it comes from one of Kevin's services."""
    given = request.headers.get("X-MCP-Secret", "")
    if not hmac.compare_digest(given.encode(), secret.encode()):
        raise sign_in_again()


ROUTES = [
    ("GET", PLANS_PATH, get_plans),
    ("POST", RECEIVE_PATH, post_invitation),
    ("POST", LOOK_PATH, post_look),
    ("POST", ANSWER_PATH, post_service_answer),
    ("GET", SEARCH_PATH, get_search),
]
