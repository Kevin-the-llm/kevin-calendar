"""The plain data that the service's parts hand to each other."""

import dataclasses


@dataclasses.dataclass(frozen=True)
class Person:
    """Someone who may use the calendar. The id holds their address."""

    id: str
    name: str


@dataclasses.dataclass(frozen=True)
class Settings:
    """One person's settings, as in shared/api/openapi.yaml."""

    time_zone: str = "UTC"
    secondary_time_zone: str | None = None
    third_time_zone: str | None = None
    world_clock: tuple = ()
    week_start: str = "monday"
    time_format: str = "12h"
    default_view: str = "automatic"
    custom_view_days: int = 4
    event_length_minutes: int = 60
    show_weekends: bool = True
    show_week_numbers: bool = False
    show_declined_events: bool = True
    dim_past_events: bool = False
    kevin: bool = True
    show_tasks: bool = True
    declined_family: bool = False
    theme: str = "system"


@dataclasses.dataclass(frozen=True)
class Calendar:
    """A calendar as one person sees it, as in shared/api/openapi.yaml."""

    id: str
    name: str
    description: str
    time_zone: str
    kind: str
    owner: Person
    role: str
    colour: str
    shown: bool
    position: int
    reminders: list
    reminders_all_day: list

    # Where the events of a subscription come from, or None.
    subscription: dict | None = None
    has_secret_address: bool = False


@dataclasses.dataclass(frozen=True)
class Event:
    """An event as in shared/api/openapi.yaml."""

    id: str
    calendar_id: str
    all_day: bool
    start: str
    end: str
    time_zone: str | None = None
    end_time_zone: str | None = None
    title: str = ""
    description: str = ""
    location: str = ""
    video_link: str = ""
    colour: str | None = None

    # Each is {"id", "name", "size"}. The files themselves are in store/files.py.
    attachments: tuple = ()
    busy: bool = True
    visibility: str = "default"
    status: str = "confirmed"
    revision: int = 1

    # "event" or "birthday", see birthdays.py. birth_year is None when nobody knows it.
    kind: str = "event"
    birth_year: int | None = None

    # A series has a rule. exdates holds its deleted occurrences and rdates those
    # that an imported one has beside the rule. The API has neither.
    rrule: str | None = None
    exdates: tuple = ()
    rdates: tuple = ()

    # Only for an occurrence that was changed by itself.
    series_id: str | None = None
    recurrence_id: str | None = None


@dataclasses.dataclass(frozen=True)
class Guest:
    """Someone who is invited to an event, as in shared/api/openapi.yaml."""

    address: str
    name: str = ""
    is_optional: bool = False
    answer: str = "needs_action"

    # What they wrote with their answer.
    note: str = ""


@dataclasses.dataclass(frozen=True)
class Organizer:
    """Who invites people to an event."""

    address: str
    name: str = ""
