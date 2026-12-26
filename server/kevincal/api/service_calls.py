"""The call for Kevin's other services in the cluster. No app makes it."""

import hmac

from ..memory import InboxDown
from . import validate
from .auth import user_id_for
from .errors import kevin_busy, not_found, sign_in_again

PLANS_PATH = "/v1/service/plans"


def get_plans(request):
    """GET /v1/service/plans"""
    reporter = request.services.plan_reporter
    if reporter.inbox is None:
        raise not_found()
    _require_secret(request, reporter.inbox.secret)
    user_id = user_id_for(request.headers.get("X-User-Email", ""))
    day = validate.one_day(request.query)
    try:
        return 200, {"plans": reporter.list_day(user_id, day)}
    except InboxDown:
        raise kevin_busy() from None


def _require_secret(request, secret):
    """Stops the call unless it comes from one of Kevin's services."""
    given = request.headers.get("X-MCP-Secret", "")
    if not hmac.compare_digest(given.encode(), secret.encode()):
        raise sign_in_again()


ROUTES = [
    ("GET", PLANS_PATH, get_plans),
]
