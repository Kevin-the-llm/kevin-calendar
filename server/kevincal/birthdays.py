"""What makes an event a birthday: a whole day that comes back every year.

The series starts on the day of birth when the year is known, so that the app can
tell someone's age."""

import datetime

from .repeats import read_rule
from .times import ONE_DAY

EVENT = "event"
BIRTHDAY = "birthday"
KINDS = (EVENT, BIRTHDAY)


def fits_birthday(event):
    """Returns whether an event can be a birthday."""
    if not event.all_day or event.rrule is None or event.series_id is not None:
        return False
    start = datetime.date.fromisoformat(event.start)
    end = datetime.date.fromisoformat(event.end)
    if end - start != ONE_DAY or not _is_yearly(event.rrule):
        return False
    return event.birth_year is None or event.birth_year <= start.year


def _is_yearly(rule):
    """Returns whether a rule comes back once a year. The one for 29 February is
    every twelfth month on its last day, so that it is there each year."""
    parts = read_rule(rule)
    interval = parts.get("INTERVAL", "1")
    if parts["FREQ"] == "MONTHLY":
        return interval == "12"
    return parts["FREQ"] == "YEARLY" and interval == "1"
