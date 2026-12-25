"""The calls about calendars from elsewhere, and for apps elsewhere."""

import dataclasses
import datetime

from ..feeds.fetcher import PROBLEMS, FeedProblem
from ..feeds.holidays import HolidayChoice, UnknownHolidays, list_countries
from . import validate
from .errors import bad_request
from .file_answer import CALENDAR_TYPE, FileAnswer

LONGEST_ADDRESS = 2000

check_code = validate.filled_text_up_to(20)

FEED_PATH = "/feeds/{token}.ics"


def optional_code(name, value):
    """The field must be a short code, or null."""
    return None if value is None else check_code(name, value)


HOLIDAY_CHECKS = {"country": check_code, "region": optional_code, "language": optional_code}

SUBSCRIPTION_CHECKS = {
    "url": validate.filled_text_up_to(LONGEST_ADDRESS),
    "holidays": lambda _name, value: validate.checked_fields(value, HOLIDAY_CHECKS, required=("country",)),
    "name": validate.CALENDAR_CHECKS["name"],
    "colour": validate.MY_CALENDAR_CHECKS["colour"],
}


def get_holidays(_request):
    """GET /v1/holidays"""
    return 200, {"countries": list_countries(datetime.date.today().year)}


def post_subscription(request):
    """POST /v1/subscriptions"""
    fields = validate.checked_fields(request.read_json(), SUBSCRIPTION_CHECKS, required=("colour",))
    if ("url" in fields) == ("holidays" in fields):
        raise bad_request("send either url or holidays")
    subscriber = request.services.subscriber
    user_id = request.person.id
    time_zone = request.services.people.settings(user_id).time_zone
    name = fields.get("name")
    try:
        if "url" in fields:
            calendar = subscriber.add_url(user_id, fields["url"], name, fields["colour"], time_zone)
        else:
            choice = HolidayChoice(**fields["holidays"])
            calendar = subscriber.add_holidays(user_id, choice, name, fields["colour"], time_zone)
    except FeedProblem as problem:
        raise bad_request(PROBLEMS[problem.kind]) from None
    except UnknownHolidays as problem:
        raise bad_request(str(problem)) from None
    return 201, dataclasses.asdict(calendar)


def refresh_subscription(request):
    """POST /v1/subscriptions/{id}/refresh"""
    calendar_id = request.path_values["id"]
    user_id = request.person.id
    # Someone without the calendar gets their 404 before anything is read.
    request.services.calendars.get(user_id, calendar_id)
    request.services.subscriber.refresh(user_id, calendar_id)
    return 200, dataclasses.asdict(request.services.calendars.get(user_id, calendar_id))


def post_feed(request):
    """POST /v1/calendars/{id}/feed"""
    token = request.services.feed_tokens.make(request.person.id, request.path_values["id"])
    return 200, {"path": FEED_PATH.replace("{token}", token)}


def delete_feed(request):
    """DELETE /v1/calendars/{id}/feed"""
    request.services.feed_tokens.remove(request.person.id, request.path_values["id"])
    return 200, {"ok": True}


def get_feed(request):
    """GET /feeds/{token}.ics, without a login"""
    owner_id, calendar_id = request.services.feed_tokens.find_calendar(request.path_values["token"])
    _calendar, content = request.services.exporter.write(owner_id, calendar_id, with_reminders=False)
    return 200, FileAnswer(content, CALENDAR_TYPE, "calendar.ics")


ROUTES = [
    ("GET", "/v1/holidays", get_holidays),
    ("POST", "/v1/subscriptions", post_subscription),
    ("POST", "/v1/subscriptions/{id}/refresh", refresh_subscription),
    ("POST", "/v1/calendars/{id}/feed", post_feed),
    ("DELETE", "/v1/calendars/{id}/feed", delete_feed),
    ("GET", FEED_PATH, get_feed),
]
