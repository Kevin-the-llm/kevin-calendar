"""The call for Kevin's other services in the cluster. No app makes it."""

import hmac

from ..memory import InboxDown
from ..memory.reporter import ACCESS_ON
from . import validate
from .auth import user_id_for
from .errors import kevin_busy, not_found, sign_in_again

PLANS_PATH = "/v1/service/plans"
SEARCH_PATH = "/v1/service/search"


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


def _require_secret(request, secret):
    """Stops the call unless it comes from one of Kevin's services."""
    given = request.headers.get("X-MCP-Secret", "")
    if not hmac.compare_digest(given.encode(), secret.encode()):
        raise sign_in_again()


ROUTES = [
    ("GET", PLANS_PATH, get_plans),
    ("GET", SEARCH_PATH, get_search),
]
