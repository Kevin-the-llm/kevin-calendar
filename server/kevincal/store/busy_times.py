"""When people at home are busy, and nothing else about their events."""

import dataclasses

from ..times import day_start_in_utc


@dataclasses.dataclass(frozen=True)
class BusyTime:
    """A span in which someone has something to do, in UTC."""

    start: str
    end: str


class BusyTimes:
    """Reads the calendars that a person owns."""

    def __init__(self, calendars, events, people):
        self.calendars = calendars
        self.events = events
        self.people = people

    def list(self, user_id, first_day, day_after, time_zone, without_event_id):
        """Returns the BusyTimes of a person, in order and without overlaps.

        The days are ISO dates in the zone of the person who asks. An invitation
        that someone didn't answer, or declined, doesn't make them busy."""
        roles = self.calendars.list_roles(user_id)
        own_time_zone = self.people.settings(user_id).time_zone
        ids_to_skip = self._list_copies(without_event_id)
        spans = []
        for instance in self.events.instances.list(user_id, first_day, day_after, time_zone):
            is_theirs = roles[instance["calendar_id"]] == "owner"
            # For a series this is the series' own id, also on changed occurrences.
            event_id = instance["series_id"] or instance["event_id"]
            if is_theirs and event_id not in ids_to_skip and _takes_time(instance):
                spans.append(_span_of(instance, own_time_zone))
        return _join(sorted(spans))

    def _list_copies(self, event_id):
        """Returns the ids of an event and of the copies that guests at home have."""
        if event_id is None:
            return set()
        uid = self.events.origins.find_uid(event_id)
        return {event_id} | {row["id"] for row in self.events.origins.list_by_uid(uid)}


def _takes_time(instance):
    """Returns whether someone can't do anything else meanwhile."""
    if not instance["busy"] or instance["status"] == "cancelled":
        return False
    return instance["my_answer"] not in ("needs_action", "declined")


def _span_of(instance, time_zone):
    """Returns (start, end) in UTC."""
    if instance["all_day"]:
        return (day_start_in_utc(instance["start"], time_zone), day_start_in_utc(instance["end"], time_zone))
    return instance["start"], instance["end"]


def _join(spans):
    """Returns BusyTimes for spans that are sorted by their start."""
    busy_times = []
    for start, end in spans:
        if start == end:
            continue
        if busy_times and start <= busy_times[-1].end:
            longer_end = max(end, busy_times[-1].end)
            busy_times[-1] = BusyTime(busy_times[-1].start, longer_end)
        else:
            busy_times.append(BusyTime(start, end))
    return busy_times
