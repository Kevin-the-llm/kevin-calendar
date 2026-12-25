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
    week_start: str = "monday"
    time_format: str = "12h"
    default_view: str = "automatic"
    custom_view_days: int = 4
    event_length_minutes: int = 60
    show_weekends: bool = True
    show_week_numbers: bool = False
    show_declined_events: bool = True
    dim_past_events: bool = True
    theme: str = "system"
