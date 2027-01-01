"""Finds which reminders a person wants as an email, and when."""

import dataclasses
import datetime

from ..times import ONE_DAY, UTC_FORMAT, moments_of_instance, utc_to_clock

# The longest reminder comes this long before the start.
DAYS_AHEAD = 28


@dataclasses.dataclass(frozen=True)
class EmailReminder:
    """One mail to send. at is a UTC datetime, and instance is as in the API."""

    at: datetime.datetime
    minutes: int
    instance: dict
    calendar_name: str


class EmailReminderFinder:
    """Goes through the events of one person."""

    def __init__(self, calendars, events):
        self.calendars = calendars
        self.events = events

    def list(self, user_id, time_zone, after, until):
        """Returns the reminders after one UTC datetime and until another.

        A calendar that isn't ticked still reminds, as on the phone."""
        calendars = {calendar.id: calendar for calendar in self.calendars.list(user_id, time_zone)}
        own_reminders = self.events.email_reminders
        if not own_reminders.has_any(user_id) and not _any_reminds(calendars.values()):
            return []
        # An all-day event can remind until its first day is over.
        first_day = utc_to_clock(after, time_zone).date() - ONE_DAY
        day_after = utc_to_clock(until, time_zone).date() + (DAYS_AHEAD + 2) * ONE_DAY
        instances = self.events.instances.list(
            user_id, first_day.isoformat(), day_after.isoformat(), time_zone)
        event_ids = set()
        for instance in instances:
            event_ids.update((instance["event_id"], instance["series_id"]))
        own_reminders = own_reminders.get_all(user_id, list(event_ids))
        reminders = []
        for instance in instances:
            if instance["status"] == "cancelled":
                continue
            calendar = calendars[instance["calendar_id"]]
            minutes_before = own_reminders.find(instance["event_id"], instance["series_id"])
            if minutes_before is None:
                minutes_before = _calendar_reminders(calendar, instance["all_day"])
            for minutes in minutes_before:
                at = _find_start(instance, time_zone) - datetime.timedelta(minutes=minutes)
                if after < at <= until:
                    reminders.append(EmailReminder(at, minutes, instance, calendar.name))
        return reminders


def _any_reminds(calendars):
    """Returns whether one of the calendars sends emails for its events."""
    return any(calendar.email_reminders or calendar.email_reminders_all_day for calendar in calendars)


def _calendar_reminders(calendar, all_day):
    """Returns what counts for an event without email reminders of its own."""
    return calendar.email_reminders_all_day if all_day else calendar.email_reminders


def _find_start(instance, time_zone):
    """Returns when an instance starts, as a UTC datetime."""
    start, _end = moments_of_instance(instance, time_zone)
    return datetime.datetime.strptime(start, UTC_FORMAT).replace(tzinfo=datetime.UTC)
