"""Keeps Kevin's inbox the same as each person's plans."""

import datetime
import threading

from ..logjson import hide_id, log
from ..times import format_utc
from . import InboxDown
from .inbox import OFF

SECONDS_BETWEEN_LOOKS = 30

# Without a change there can still be a new plan, because time passes.
TIME_BETWEEN_FULL_LOOKS = datetime.timedelta(hours=1)

# What Kevin's other services hear about a person's calendar. Somebody without
# one should not be told to switch something on there.
ACCESS_ON = "on"
ACCESS_OFF = "off"
NO_CALENDAR = "no_calendar"


def _utc_now():
    """Returns the moment it is now."""
    return datetime.datetime.now(datetime.UTC)


class PlanReporter:
    """Compares a person's plans with what the inbox got, and sends the rest.

    inbox is None on a home server without one. Then this does nothing."""

    def __init__(self, inbox, auth, people, changes, plans, reported, clock=_utc_now):
        self.inbox = inbox
        self.auth = auth
        self.people = people
        self.changes = changes
        self.plans = plans
        self.reported = reported
        self.clock = clock
        # Person to (their newest change, when it was) of the last full look.
        self._last_looks = {}
        self._is_stopping = threading.Event()
        self._thread = threading.Thread(target=self._run, daemon=True)

    def start(self):
        """Starts the thread, if there is an inbox."""
        if self.inbox is not None:
            self._thread.start()

    def stop(self):
        """Stops the thread after the plan it is busy with."""
        self._is_stopping.set()
        if self._thread.is_alive():
            self._thread.join()

    def is_on(self, user_id):
        """Returns whether Kevin reads the person's plans. Raises InboxDown."""
        return self.inbox.is_on(user_id)

    def switch(self, user_id, is_on):
        """Lets Kevin read the plans or stops him. Returns how it is now."""
        is_on_now = self.inbox.switch(user_id, is_on)
        if not is_on_now:
            self.reported.forget_person(user_id)
        # Someone who turned it on should not wait an hour for the first look.
        self._last_looks.pop(user_id, None)
        return is_on_now

    def find_access(self, user_id):
        """Returns whether Kevin may read a person's calendar, as one of the
        ACCESS words. Raises InboxDown."""
        if not self.auth.is_owner(user_id):
            return NO_CALENDAR
        if self.people.settings(user_id).kevin and self.inbox.is_on(user_id):
            return ACCESS_ON
        return ACCESS_OFF

    def list_day(self, user_id, day):
        """Returns what a person has on one day. Check find_access() first."""
        time_zone = self.people.settings(user_id).time_zone
        return self.plans.list_day(user_id, time_zone, day)

    def find_by_words(self, user_id, words):
        """Returns the person's plans with these words. Check find_access() first."""
        time_zone = self.people.settings(user_id).time_zone
        return self.plans.find_by_words(user_id, time_zone, words, self.clock())

    def _run(self):
        """Works until stop() is called."""
        while not self._is_stopping.wait(SECONDS_BETWEEN_LOOKS):
            self.report_all()

    def report_all(self):
        """Brings the inbox up to date for everyone."""
        for person in self.people.everyone():
            try:
                self._report_if_due(person.id)
            except InboxDown as problem:
                log("plans_not_sent", problem=str(problem))
                return
            except Exception as error:  # One person's plans must not stop the others'.
                log("plans_failed", user=hide_id(person.id), error=type(error).__name__)

    def _report_if_due(self, user_id):
        """Looks at a person's plans after a change, or when an hour is over."""
        if self._is_stopping.is_set() or not self.auth.is_owner(user_id):
            return
        settings = self.people.settings(user_id)
        if not settings.kevin:
            return
        now = self.clock()
        # Read before the plans: a change that comes meanwhile gets its own look.
        newest_change = self.changes.latest_for(user_id)
        last_look = self._last_looks.get(user_id)
        if last_look is not None:
            seen_change, looked_at = last_look
            if seen_change == newest_change and now - looked_at < TIME_BETWEEN_FULL_LOOKS:
                return
        if self.inbox.is_on(user_id):
            self._report(user_id, settings.time_zone, now)
        else:
            # Once it is on again, Kevin gets every coming plan afresh.
            self.reported.forget_person(user_id)
        self._last_looks[user_id] = (newest_change, now)

    def _report(self, user_id, time_zone, now):
        """Sends what is new, changed or gone since the last time."""
        reported_plans = self.reported.list(user_id)
        for plan in self.plans.list(user_id, time_zone, now):
            content_key = self.reported.make_content_key(plan.describe())
            old_report = reported_plans.pop(plan.id, None)
            if old_report is not None and old_report.content_key == content_key:
                continue
            change = "new" if old_report is None else "changed"
            if self.inbox.send(user_id, _make_item(plan, change, now)) == OFF:
                return
            self.reported.save(user_id, plan.id, content_key, plan.ends)
        for plan_id, old_report in reported_plans.items():
            # A plan that is over just leaves the list. Any other was taken away.
            if old_report.ends > format_utc(now):
                item = {"source_id": plan_id, "change": "deleted"}
                if self.inbox.send(user_id, item) == OFF:
                    return
            self.reported.forget(user_id, plan_id)


def _make_item(plan, change, now):
    """Returns a plan in the form that the inbox takes from every app."""
    return {
        "source_id": plan.id,
        "change": change,
        "written_by": "person" if plan.is_own_words else "others",
        "text": plan.text,
        "sent_at": now.isoformat(),
        "starts_at": plan.starts,
        "ends_at": plan.ends,
    }
