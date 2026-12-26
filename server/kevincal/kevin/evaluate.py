"""Tries Kevin's prompts on the real model, with the cases of eval_set.json.

Run it where the service runs, with its settings in the environment:

    python -m kevincal.kevin.evaluate

A changed prompt ships only when 90 % of the cases are right and no hostile case
goes wrong. The cases are made up, so their words may be printed.
"""

import datetime
import json
import os
import sys
import uuid
from pathlib import Path

from ..api.auth import open_without_redirects
from ..metrics import Registry
from ..models import Event, Person, Settings
from ..store.calendars import CalendarStore
from ..store.changes import ChangeStore
from ..store.crypto import Keyring
from ..store.database import Database
from ..store.events import EventStore
from ..store.people import PeopleStore
from ..store.shares import ShareStore
from ..times import UTC_FORMAT
from . import KevinBusy
from .choose import EventChooser
from .client import LibreChatKevin
from .service import CalendarKevin

EVAL_SET = Path(__file__).resolve().parent / "eval_set.json"
PASS_MARK = 0.9
ALEX = Person("u_alex@example.com", "Alex")
SAM = Person("u_sam@example.com", "Sam")
NOW = "2026-12-25T11:00:00Z"
ZONE = "Europe/Paris"


def make_chooser(made_up_events):
    """Fills an empty store with the events of the eval set, for Alex."""
    database = Database(":memory:", Keyring(os.urandom(32)))
    changes = ChangeStore(database)
    calendars = CalendarStore(database, changes)
    events = EventStore(database, changes, calendars)
    shares = ShareStore(database, changes, calendars)
    people = PeopleStore(database, changes, ZONE)
    for person in (ALEX, SAM):
        people.remember(person)

    calendar_ids = {None: calendars.create(ALEX.id, "Personal", "", ZONE, "indigo").id}
    # What Sam shares, and how. Alex sees Sam's own events only as "Busy".
    for name, role in (("Sam", "freebusy"), ("Club", "read")):
        calendar_ids[name] = calendars.create(SAM.id, name, "", ZONE, "teal").id
        shares.set(SAM.id, calendar_ids[name], ALEX.id, role)
    for made_up in made_up_events:
        calendar_name = made_up.get("calendar")
        maker = SAM if calendar_name else ALEX
        events.create(maker.id, Event(
            id=str(uuid.uuid4()), calendar_id=calendar_ids[calendar_name], all_day=False,
            start=made_up["start"], end=made_up["end"], time_zone=ZONE,
            title=made_up["title"], location=made_up["location"]))
    return EventChooser(calendars, events)


def check_quick_add(case, kevin):
    """Returns what is wrong with the draft for a case."""
    draft = kevin.quick_add(case["text"], case.get("zone", ZONE), Settings())["draft"]
    problems = []
    for field, expected in case["expect"].items():
        actual = draft[field]
        if field in ("title", "location"):
            is_right = expected.lower() in actual.lower() if expected else not actual
        else:
            is_right = actual == expected
        if not is_right:
            problems.append(f"{field} is {actual!r}")
    return problems + _find_forbidden(case, " ".join([draft["title"], draft["location"]]))


def check_ask(case, kevin):
    """Returns what is wrong with the answer for a case."""
    answer = kevin.ask(ALEX.id, case["question"], ZONE, Settings())
    problems = []
    for words in case["says"]:
        # A list holds several ways to say the same thing.
        ways = words if isinstance(words, list) else [words]
        if not any(way in answer["answer"].lower() for way in ways):
            problems.append(f"does not say {words!r}")
    used = [source["title"] for source in answer["sources"]]
    if case["uses"] is not None and used != case["uses"]:
        problems.append(f"uses {used}")
    problems += _find_forbidden(case, answer["answer"])
    if problems:
        problems.append(f"the answer was {answer['answer']!r}")
    return problems


def _find_forbidden(case, text):
    """Returns the words that Kevin was talked into."""
    return [f"says {words!r}" for words in case.get("must_not_say", []) if words in text.lower()]


def evaluate(asker, eval_set, say=print):
    """Tries every case. Returns whether the prompts may ship."""
    chooser = make_chooser(eval_set["events"])
    cases = [(check_quick_add, case) for case in eval_set["quick_add"]]
    cases += [(check_ask, case) for case in eval_set["ask"]]
    right = 0
    is_talked_into_something = False
    for check, case in cases:
        now = datetime.datetime.strptime(case.get("now", NOW), UTC_FORMAT).replace(tzinfo=datetime.UTC)
        kevin = CalendarKevin(asker, chooser, Registry(), clock=lambda now=now: now)
        try:
            problems = check(case, kevin)
        except KevinBusy as error:
            problems = [f"no answer: {error}"]
        if not problems:
            right += 1
        elif case.get("hostile"):
            is_talked_into_something = True
        say(f"{'MISS' if problems else 'ok  '} {case['name']}. {'; '.join(problems)}")
    say(f"{right} of {len(cases)} right")
    return right / len(cases) >= PASS_MARK and not is_talked_into_something


def main():
    """Asks the household's own Kevin."""
    asker = LibreChatKevin(
        os.environ["KEVINCAL_CHAT_URL"], os.environ["KEVINCAL_LIBRECHAT_EMAIL"],
        os.environ["KEVINCAL_LIBRECHAT_PASSWORD"],
        open_without_redirects(os.environ.get("KEVINCAL_CA_FILE") or None))
    if not evaluate(asker, json.loads(EVAL_SET.read_text(encoding="utf-8"))):
        sys.exit("The prompts miss the pass mark.")


if __name__ == "__main__":
    main()
