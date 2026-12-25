"""Checks what Kevin says before anyone sees it.

His answer is made from other people's words, so it is not trusted either. Only
the form that was asked for is read, and every day and time is checked. What does
not fit is marked for the person to look at, not guessed at in silence.
"""

import dataclasses
import datetime
import re
import unicodedata
import zoneinfo

from ..store.words import list_words
from ..times import CLOCK_FORMAT, DAY_FORMAT, ONE_DAY

LONGEST_TITLE = 200
LONGEST_LOCATION = 300
LONGEST_ANSWER = 1500
LAST_YEAR = 2200

WEEKDAY_CODES = ("MO", "TU", "WE", "TH", "FR", "SA", "SU")
WEEKDAY_NAMES = (
    ("monday", "mon"), ("tuesday", "tue", "tues"), ("wednesday", "wed"),
    ("thursday", "thu", "thur", "thurs"), ("friday", "fri"), ("saturday", "sat"), ("sunday", "sun"))

QUICK_ADD_LABELS = ("TITLE", "DATE", "START", "END", "LAST DAY", "REPEAT", "WHERE")

REMOVED_LINK = "[link removed]"
LINK = re.compile(
    r"\b[a-z][a-z0-9+.-]*://[^\s<>\"']+"
    r"|\b(?:[a-z0-9-]+\.)+[a-z]{2,24}\b(?::\d+)?(?:/[^\s<>\"']*)?"
    r"|\b(?:\d{1,3}\.){3}\d{1,3}\b(?::\d+)?(?:/[^\s<>\"']*)?", re.IGNORECASE)


@dataclasses.dataclass(frozen=True)
class QuickAdd:
    """What a sentence is read with."""

    sentence: str
    today: datetime.date
    time_zone: str
    length_minutes: int


def clean(text):
    """Returns text without marks that nobody can see."""
    characters = []
    for position, character in enumerate(text):
        category = unicodedata.category(character)
        if character == "\n":
            characters.append(character)
        elif category == "Cc":
            characters.append(" ")
        elif _is_joiner(character):
            # Emoji and some scripts need these. English text doesn't.
            neighbours = text[max(0, position - 1):position] + text[position + 1:position + 2]
            if len(neighbours) == 2 and not neighbours[0].isascii() and not neighbours[1].isascii():
                characters.append(character)
        elif category != "Cf":
            characters.append(character)
    return "".join(characters)


def _is_joiner(character):
    """Returns whether a character joins its neighbours, or keeps them apart."""
    return character in "\u200c\u200d"


def remove_links(text, own_words):
    """Takes out each web address that is not in the person's own words.

    So an event can't make Kevin hand someone a bad link."""
    own_links = {match.group().lower() for match in LINK.finditer(own_words)}

    def replace(match):
        link = match.group()
        if link.lower() in own_links or _is_run_together(link):
            return link
        return REMOVED_LINK
    return LINK.sub(replace, text)


def _is_run_together(link):
    """Returns whether this is a missing space, like "Dr.Jones", and no address."""
    before, _dot, after = link.partition(".")
    return before.isalpha() and after.isalpha() and after.istitle()


def read_answer(answer, question, event_count):
    """Returns (answer, numbers of the events used), or None without an answer."""
    lines = []
    used = []
    for line in clean(answer).splitlines():
        label, colon, value = line.strip().strip("*").partition(":")
        if colon and label.strip().upper() == "USED":
            used = _read_numbers(value, event_count)
        else:
            lines.append(line.replace("**", "").rstrip())
    text = remove_links("\n".join(lines).strip(), question)
    if not text:
        return None
    return _cut(text, LONGEST_ANSWER), used


def read_explanation(answer, log_text):
    """Returns what Kevin says about a log, or None without an answer.

    A file name looks like a web address, so what is in the log may stay."""
    text = remove_links(clean(answer).replace("**", "").strip(), log_text)
    return _cut(text, LONGEST_ANSWER) or None


def _read_numbers(text, largest):
    """Returns the numbers in a text from 1 to largest, each once."""
    numbers = []
    for digits in re.findall(r"\b[0-9]{1,4}\b", text):
        number = int(digits)
        if 1 <= number <= largest and number not in numbers:
            numbers.append(number)
    return numbers


def read_quick_add(answer, request):
    """Returns the KevinDraft of the API, or None for an answer of another form."""
    parts = _read_labels(clean(answer), QUICK_ADD_LABELS)
    if "TITLE" not in parts or "DATE" not in parts:
        return None
    unsure = []
    title = _read_words(parts, "TITLE", "title", request, unsure)
    if not title:
        title = _cut(" ".join(request.sentence.split()), LONGEST_TITLE)
        unsure.append("title")
    first_day = _read_first_day(parts["DATE"], request, unsure)
    times = _read_times(parts, first_day, request, unsure)
    rule = _read_repeat(parts, first_day, unsure)
    location = _read_words(parts, "WHERE", "location", request, unsure)
    draft = {"title": title, **times, "rrule": rule, "location": location}
    return {"draft": draft, "unsure": list(dict.fromkeys(unsure))}


def _read_labels(answer, labels):
    """Returns the words behind each label. "none" is the same as no words."""
    parts = {}
    for line in answer.splitlines():
        label, colon, value = line.replace("**", "").partition(":")
        label = label.strip().upper()
        if not colon or label not in labels or label in parts:
            continue
        value = " ".join(value.split()).strip("\"“”")
        parts[label] = "" if value.lower().rstrip(".") == "none" else value
    return parts


def _read_words(parts, label, field, request, unsure):
    """Returns a title or a place."""
    if label not in parts:
        unsure.append(field)
    longest = LONGEST_TITLE if field == "title" else LONGEST_LOCATION
    words = remove_links(parts.get(label, ""), request.sentence)
    return _cut(words.replace("‹", "<").replace("›", ">"), longest)


def _read_first_day(text, request, unsure):
    """Returns the day the event starts, or today without a day that can be."""
    day = _read_day(text)
    if day is None:
        unsure.append("day")
        return request.today
    if day < request.today or not _fits_named_weekday(day, request.sentence):
        unsure.append("day")
    return day


def _fits_named_weekday(day, sentence):
    """Returns whether a day is one that the sentence names, if it names any."""
    words = set(list_words(sentence))
    named_weekdays = []
    for weekday, names in enumerate(WEEKDAY_NAMES):
        if words.intersection(names):
            named_weekdays.append(weekday)
    return not named_weekdays or day.weekday() in named_weekdays


def _read_times(parts, first_day, request, unsure):
    """Returns all_day, start and end of the draft."""
    start = _read_clock(parts, "START", "start", unsure)
    end = _read_clock(parts, "END", "end", unsure)
    last_day = _read_day(parts.get("LAST DAY", ""))
    if parts.get("LAST DAY") and (last_day is None or last_day < first_day):
        unsure.append("end")
        last_day = None
    if start is None:
        day_after = (last_day or first_day) + ONE_DAY
        return {"all_day": True, "start": first_day.isoformat(), "end": day_after.isoformat()}

    starts = datetime.datetime.combine(first_day, start)
    ends = starts + datetime.timedelta(minutes=request.length_minutes)
    if end is not None:
        ends = datetime.datetime.combine(last_day or first_day, end)
        if ends <= starts:
            # A party from 22:00 to 02:00 ends on the next day.
            ends += ONE_DAY
    else:
        ends = datetime.datetime.combine(last_day or ends.date(), ends.time())
        unsure.append("end")
    for field, moment in (("start", starts), ("end", ends)):
        if not _is_on_the_clock(moment, request.time_zone):
            unsure.append(field)
    return {"all_day": False, "start": starts.strftime(CLOCK_FORMAT), "end": ends.strftime(CLOCK_FORMAT)}


def _is_on_the_clock(clock_time, time_zone):
    """Returns whether a clock time exists. In spring an hour is skipped."""
    zone = zoneinfo.ZoneInfo(time_zone)
    moment = clock_time.replace(tzinfo=zone).astimezone(datetime.UTC)
    return moment.astimezone(zone).replace(tzinfo=None, fold=0) == clock_time


def _read_day(text):
    """Returns a day like 2026-12-25, which can have a weekday before it, or None."""
    match = re.search(r"\b\d{4}-\d{2}-\d{2}\b", text)
    if match is None:
        return None
    try:
        day = datetime.datetime.strptime(match.group(), DAY_FORMAT).date()
    except ValueError:
        return None
    return day if day.year <= LAST_YEAR else None


def _read_clock(parts, label, field, unsure):
    """Returns a clock time, or None when there is none."""
    text = parts.get(label)
    if text == "":
        return None
    match = re.fullmatch(r"([01]?\d|2[0-3]):([0-5]\d)", text or "")
    if match is None:
        unsure.append(field)
        return None
    return datetime.time(int(match[1]), int(match[2]))


def _read_repeat(parts, first_day, unsure):
    """Returns the rule for one of the repeats that Kevin can choose from."""
    weekday = WEEKDAY_CODES[first_day.weekday()]
    rules = {
        "": None,
        "daily": "FREQ=DAILY",
        "weekdays": "FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR",
        "weekly": f"FREQ=WEEKLY;BYDAY={weekday}",
        "monthly": f"FREQ=MONTHLY;BYMONTHDAY={first_day.day}",
        "yearly": "FREQ=YEARLY",
    }
    repeat = parts.get("REPEAT", "?").lower().rstrip(".")
    if repeat not in rules:
        unsure.append("repeat")
        return None
    if repeat == "weekdays" and weekday in ("SA", "SU"):
        unsure.append("day")
    return rules[repeat]


def _cut(text, longest):
    """Shortens a text that is too long."""
    return text if len(text) <= longest else text[:longest - 1].rstrip() + "…"
