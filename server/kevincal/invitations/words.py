"""The email around an invitation, for people whose app shows only its words."""

import datetime

from ..repeats import read_time

ANSWER_WORDS = {
    "accepted": "Accepted",
    "tentative": "Maybe",
    "declined": "Declined",
}
LONGEST_SUBJECT_TITLE = 200


def write_when(event):
    """Returns when an event is, like "Mon 4 Jan 2027, 09:00 to 10:00 (Europe/Paris)"."""
    start = read_time(event.start)
    end = read_time(event.end)
    if event.all_day:
        last_day = end - datetime.timedelta(days=1)
        if last_day == start:
            return _write_day(start)
        return f"{_write_day(start)} to {_write_day(last_day)}"
    end_words = f"{end:%H:%M}"
    if end.date() != start.date():
        end_words = f"{_write_day(end)}, {end:%H:%M}"
    if event.end_time_zone:
        return f"{_write_day(start)}, {start:%H:%M} ({event.time_zone}) to {end_words} ({event.end_time_zone})"
    return f"{_write_day(start)}, {start:%H:%M} to {end_words} ({event.time_zone})"


def _write_day(moment):
    """Returns a day like "Mon 4 Jan 2027"."""
    return f"{moment:%a} {moment.day} {moment:%b %Y}"


def write_invitation_mail(event, organizer, is_update):
    """Returns (subject, text) for the guests of an event."""
    title = _title_of(event)
    word = "Updated invitation" if is_update else "Invitation"
    lines = [f"{organizer.name or organizer.address} invites you to {title}.", "", f"When: {write_when(event)}"]
    if event.rrule is not None:
        lines.append("It repeats. This is the first time.")
    if event.location:
        lines.append(f"Where: {event.location}")
    if event.video_link:
        lines.append(f"Video call: {event.video_link}")
    if event.description:
        lines += ["", event.description]
    return f"{word}: {_shorten(title)}", "\n".join(lines)


def write_cancellation_mail(event, organizer):
    """Returns (subject, text) for people who don't have to come any more."""
    title = _title_of(event)
    text = f"{organizer.name or organizer.address} cancelled {title}.\n\nIt was: {write_when(event)}"
    return f"Cancelled: {_shorten(title)}", text


def write_answer_mail(event, name, answer, note):
    """Returns (subject, text) for the organizer of an event."""
    title = _title_of(event)
    sentences = {
        "accepted": f"{name} comes to {title}.",
        "tentative": f"{name} may come to {title}.",
        "declined": f"{name} doesn't come to {title}.",
    }
    lines = [sentences[answer], "", f"When: {write_when(event)}"]
    if note:
        lines += ["", note]
    return f"{ANSWER_WORDS[answer]}: {_shorten(title)}", "\n".join(lines)


def _title_of(event):
    """Returns the title on one line."""
    return " ".join(event.title.split()) or "an event without a title"


def _shorten(title):
    """Cuts a title that is too long for a subject."""
    return title[:LONGEST_SUBJECT_TITLE]
