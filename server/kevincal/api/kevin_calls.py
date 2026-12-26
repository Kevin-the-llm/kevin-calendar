"""The calls that ask Kevin, which keep nothing, and the switch for his memory."""

from ..kevin import KevinBusy
from ..memory import InboxDown, SharedLogin
from . import validate
from .errors import kevin_busy, kevin_off, not_found, shared_login


def post_quick_add(request):
    """POST /v1/kevin/quick-add"""
    sentence, time_zone = validate.words_for_kevin(request.read_json(), "text")
    settings = _settings_with_kevin(request)
    try:
        return 200, request.services.kevin.quick_add(sentence, time_zone, settings)
    except KevinBusy:
        raise kevin_busy() from None


def post_ask(request):
    """POST /v1/kevin/ask"""
    question, time_zone = validate.words_for_kevin(request.read_json(), "question")
    settings = _settings_with_kevin(request)
    try:
        return 200, request.services.kevin.ask(request.person.id, question, time_zone, settings)
    except KevinBusy:
        raise kevin_busy() from None


def get_memory(request):
    """GET /v1/kevin/memory"""
    reporter = request.services.plan_reporter
    if reporter.inbox is None:
        return 200, {"available": False, "on": False}
    try:
        return 200, {"available": True, "on": reporter.is_on(request.person.id)}
    except InboxDown:
        raise kevin_busy() from None


def put_memory(request):
    """PUT /v1/kevin/memory"""
    is_on = validate.memory_switch(request.read_json())
    reporter = request.services.plan_reporter
    if reporter.inbox is None:
        raise not_found()
    try:
        return 200, {"available": True, "on": reporter.switch(request.person.id, is_on)}
    except SharedLogin:
        raise shared_login() from None
    except InboxDown:
        raise kevin_busy() from None


def _settings_with_kevin(request):
    """Returns the person's settings, unless they switched Kevin off."""
    settings = request.services.people.settings(request.person.id)
    if not settings.kevin:
        raise kevin_off()
    return settings


ROUTES = [
    ("POST", "/v1/kevin/quick-add", post_quick_add),
    ("POST", "/v1/kevin/ask", post_ask),
    ("GET", "/v1/kevin/memory", get_memory),
    ("PUT", "/v1/kevin/memory", put_memory),
]
