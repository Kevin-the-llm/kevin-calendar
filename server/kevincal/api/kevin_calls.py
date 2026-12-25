"""The calls that ask Kevin. They change and keep nothing."""

from ..kevin import KevinBusy
from . import validate
from .errors import kevin_busy, kevin_off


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


def _settings_with_kevin(request):
    """Returns the person's settings, unless they switched Kevin off."""
    settings = request.services.people.settings(request.person.id)
    if not settings.kevin:
        raise kevin_off()
    return settings


ROUTES = [
    ("POST", "/v1/kevin/quick-add", post_quick_add),
    ("POST", "/v1/kevin/ask", post_ask),
]
