"""Writes Google's events as the lines of an iCalendar file.

The importer reads files, so an event from Google and the same one from Google's
export are treated alike, and find each other by their UID.
"""

import datetime
import zoneinfo

from ..ical.colours import read_colour
from ..ical.files import FoundCalendar, find_uid, group_by_uid
from ..ical.texts import write_text
from ..ical.zones import find_by_name

UTC_TIME = "%Y%m%dT%H%M%SZ"
CLOCK_TIME = "%Y%m%dT%H%M%S"

# Where someone works that day, which Google shows beside the events.
WORKING_LOCATION = "workingLocation"

BIRTHDAY = "birthday"

CANCELLED = "cancelled"

# Google's colours for single events, by its colorId, as its own apps draw them.
EVENT_COLOURS = {
    "1": "#7986CB", "2": "#33B679", "3": "#8E24AA", "4": "#E67C73", "5": "#F6BF26", "6": "#F4511E",
    "7": "#039BE5", "8": "#616161", "9": "#3F51B5", "10": "#0B8043", "11": "#D50000",
}

ANSWERS = {"accepted": "ACCEPTED", "declined": "DECLINED", "tentative": "TENTATIVE"}


def describe_calendar(entry):
    """Returns what the app needs to know of an entry in Google's calendar list."""
    return {
        "google_calendar_id": entry["id"],
        "name": (entry.get("summaryOverride") or entry.get("summary") or "Google Calendar")[:200],
        "description": entry.get("description", "")[:8000],
        "time_zone": find_by_name(entry.get("timeZone", "")),
        "colour": read_colour(entry.get("backgroundColor", "")),
    }


def make_found_calendar(google_events):
    """Returns the events of a calendar as a FoundCalendar for the importer."""
    series_uids = {}
    for google_event in google_events:
        # A deleted day of a series that stays out must find no series either.
        if "iCalUID" in google_event and google_event.get("eventType") != WORKING_LOCATION:
            series_uids[google_event["id"]] = google_event["iCalUID"]
    blocks = []
    for google_event in google_events:
        # A deleted occurrence often comes without a UID of its own.
        uid = google_event.get("iCalUID") or series_uids.get(google_event.get("recurringEventId"))
        if uid is not None and _belongs_in_calendar(google_event, series_uids):
            blocks.append(_write_event(google_event, uid))
    # Google promises no order, and another one would make a series look changed.
    groups = group_by_uid(sorted(blocks))
    groups.sort(key=_uid_of)
    return FoundCalendar(
        name="", description="", time_zone=None, colour=None, groups=groups, zone_blocks=[])


def count_before(found_calendar, uid):
    """Returns how many events of a FoundCalendar come before a UID."""
    count = 0
    for group in found_calendar.groups:
        if _uid_of(group) < uid:
            count += 1
    return count


def find_uid_at(found_calendar, place):
    """Returns the UID of the event at a place, or None after the last one."""
    if place >= len(found_calendar.groups):
        return None
    return _uid_of(found_calendar.groups[place])


def _uid_of(group):
    """Returns the UID that the blocks of a group share."""
    return find_uid(group[0]) or ""


def _belongs_in_calendar(google_event, series_uids):
    """Returns whether the importer can do something with an event."""
    if google_event.get("eventType") == WORKING_LOCATION:
        return False
    if google_event.get("status") == CANCELLED:
        # A deleted occurrence only means something to its series.
        return google_event.get("recurringEventId") in series_uids and "originalStartTime" in google_event
    return "start" in google_event


def _write_event(google_event, uid):
    """Returns the lines of an event."""
    start = google_event.get("start") or google_event["originalStartTime"]
    lines = [f"UID:{write_text(uid)}", _write_time("DTSTART", start)]
    if "end" in google_event and not google_event.get("endTimeUnspecified"):
        lines.append(_write_time("DTEND", google_event["end"]))
    if "originalStartTime" in google_event:
        lines.append(_write_time("RECURRENCE-ID", google_event["originalStartTime"]))
    for rule in google_event.get("recurrence", []):
        lines.append(_on_one_line(rule))
    lines += _write_words(google_event)
    lines += _write_choices(google_event)
    lines += _write_people(google_event)
    lines += _write_reminders(google_event)
    return lines


def _write_time(name, google_time):
    """Returns the line for a time of Google: a day, or a moment with its zone."""
    if "date" in google_time:
        return f"{name};VALUE=DATE:{google_time['date'].replace('-', '')}"
    moment = datetime.datetime.fromisoformat(google_time["dateTime"])
    zone = find_by_name(google_time.get("timeZone", ""))
    if zone is None:
        return f"{name}:{moment.astimezone(datetime.UTC).strftime(UTC_TIME)}"
    clock_time = moment.astimezone(zoneinfo.ZoneInfo(zone))
    return f"{name};TZID={zone}:{clock_time.strftime(CLOCK_TIME)}"


def _write_words(google_event):
    """Returns the lines for what the person typed, and for the links."""
    lines = []
    for name, field in (("SUMMARY", "summary"), ("DESCRIPTION", "description"), ("LOCATION", "location")):
        if google_event.get(field):
            lines.append(f"{name}:{write_text(google_event[field])}")
    if google_event.get("hangoutLink"):
        lines.append(f"X-GOOGLE-CONFERENCE:{_on_one_line(google_event['hangoutLink'])}")
    for attachment in google_event.get("attachments", []):
        lines.append(f"ATTACH:{_on_one_line(attachment['fileUrl'])}")
    return lines


def _write_choices(google_event):
    """Returns the lines for the fields with a fixed list of values."""
    lines = [f"STATUS:{google_event.get('status', 'confirmed').upper()}"]
    if google_event.get("eventType") == BIRTHDAY:
        lines.append("X-KEVIN-KIND:BIRTHDAY")
    if google_event.get("transparency") == "transparent":
        lines.append("TRANSP:TRANSPARENT")
    if google_event.get("visibility", "default") != "default":
        lines.append(f"CLASS:{google_event['visibility'].upper()}")
    if google_event.get("colorId") in EVENT_COLOURS:
        lines.append(f"COLOR:{EVENT_COLOURS[google_event['colorId']]}")
    return lines


def _write_people(google_event):
    """Returns the lines for the organizer and the guests, which our export keeps."""
    attendees = google_event.get("attendees", [])
    lines = []
    organizer = google_event.get("organizer", {})
    if attendees and organizer.get("email"):
        lines.append(f"ORGANIZER{_write_name(organizer)}:mailto:{_on_one_line(organizer['email'])}")
    for attendee in attendees:
        if attendee.get("email"):
            answer = ANSWERS.get(attendee.get("responseStatus"), "NEEDS-ACTION")
            lines.append(
                f"ATTENDEE{_write_name(attendee)};PARTSTAT={answer}:mailto:{_on_one_line(attendee['email'])}")
    return lines


def _write_name(person):
    """Returns the name of a person as a parameter, or nothing."""
    name = _on_one_line(person.get("displayName", "")).replace('"', "'")
    return f';CN="{name}"' if name else ""


def _write_reminders(google_event):
    """Returns the lines for the event's own reminders, if it has any."""
    reminders = google_event.get("reminders", {"useDefault": True})
    if reminders.get("useDefault"):
        return []
    # Without this mark, an event that someone made silent would ring here.
    lines = ["X-KEVIN-REMINDERS:OWN"]
    for reminder in reminders.get("overrides", []):
        lines += ["BEGIN:VALARM", f"TRIGGER:-PT{int(reminder['minutes'])}M", "END:VALARM"]
    return lines


def _on_one_line(text):
    """Returns a text without line ends, which would start a line of its own."""
    return " ".join(text.split())
