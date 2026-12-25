"""Makes subscriptions, and keeps them the same as what they come from."""

import dataclasses
import datetime
import threading

from ..ical.files import read_calendar
from ..ical.parts import NotACalendar
from ..logjson import hide_id, log
from ..store.calendars import NotFound
from ..store.subscriptions import Source
from .fetcher import FeedProblem, host_of
from .holidays import HolidayChoice, check_choice, name_choice, write_holidays

HOURS_BETWEEN_READS = 6
HOURS_BETWEEN_HOLIDAYS = 24

# With the seconds of the fetcher, this stays under the minute a proxy waits.
SECONDS_TO_WRITE = 20
SECONDS_BETWEEN_LOOKS = 60


class Subscriber:
    """Reads sources into calendars, when a person asks and by itself."""

    def __init__(self, calendars, subscriptions, importer, fetcher, metrics, today=datetime.date.today):
        self.calendars = calendars
        self.subscriptions = subscriptions
        self.importer = importer
        self.fetcher = fetcher
        self.metrics = metrics
        self.today = today
        # Two reads of the same source at once would get in each other's way.
        self._is_reading = threading.Lock()
        self._is_stopping = threading.Event()
        self._thread = threading.Thread(target=self._run, daemon=True)

    def add_url(self, user_id, url, name, colour, time_zone):
        """Subscribes to an address. Returns the calendar. Raises FeedProblem."""
        source = Source(name=host_of(url), url=url)
        return self._add(user_id, source, name, colour, time_zone, HOURS_BETWEEN_READS)

    def add_holidays(self, user_id, choice, name, colour, time_zone):
        """Subscribes to the holidays of a HolidayChoice. Returns the calendar.
        Raises UnknownHolidays."""
        check_choice(choice, self.today().year)
        source = Source(name=name_choice(choice, self.today().year), holidays=dataclasses.asdict(choice))
        name = name or f"Holidays ({source.name})"
        return self._add(user_id, source, name, colour, time_zone, HOURS_BETWEEN_HOLIDAYS)

    def _add(self, user_id, source, name, colour, time_zone, refresh_hours):
        """Makes the calendar, once its source can be read."""
        found_calendar, read_source = self._read(source)
        if found_calendar is None:
            raise FeedProblem("server_error")
        with self.calendars.database.transaction():
            calendar = self.calendars.create(
                user_id, name or found_calendar.name, found_calendar.description,
                found_calendar.time_zone or time_zone, colour, kind="subscription")
            # Without the etag of the file, because its events are not in yet.
            self.subscriptions.create(calendar.id, source, refresh_hours)
            # Someone else's events should not ring until the person asks for it.
            self.calendars.change_mine(user_id, calendar.id, {"reminders": [], "reminders_all_day": []})
        with self._is_reading:
            self._write(user_id, calendar.id, found_calendar, read_source)
        return self.calendars.get(user_id, calendar.id)

    def refresh(self, calendar_id):
        """Reads a subscription's source again. A problem is noted, not raised."""
        with self._is_reading:
            subscription = self.subscriptions.find(calendar_id)
            if subscription is None:
                raise NotFound()
            # Whoever asked may not see every event, and those would seem to be gone.
            owner_id, source = subscription
            try:
                found_calendar, source = self._read(source)
            except FeedProblem as problem:
                self.subscriptions.note_problem(calendar_id, problem.kind)
                return
            if found_calendar is None:
                self.subscriptions.note_success(calendar_id, source)
                return
            self._write(owner_id, calendar_id, found_calendar, source)

    def _read(self, source):
        """Returns (FoundCalendar, the source as it is now). The first one is None
        when nothing changed since the last time."""
        try:
            found_calendar, source = self._read_uncounted(source)
        except FeedProblem as problem:
            self.metrics.increase("kevincal_feed_reads_total", result=problem.kind)
            raise
        self.metrics.increase("kevincal_feed_reads_total", result="ok")
        return found_calendar, source

    def _read_uncounted(self, source):
        """Does what _read() says."""
        if source.holidays is not None:
            content = write_holidays(HolidayChoice(**source.holidays), self.today())
            return read_calendar(content), source
        fetched_file = self.fetcher.fetch(source.url, source.etag)
        if fetched_file is None:
            return None, source
        try:
            found_calendar = read_calendar(fetched_file.content, source.name)
        except NotACalendar:
            raise FeedProblem("not_a_calendar") from None
        return found_calendar, dataclasses.replace(source, etag=fetched_file.etag)

    def _write(self, user_id, calendar_id, found_calendar, source):
        """Puts the events into the calendar. If time runs out, the subscription
        stays due and the thread goes on with it."""
        if self.importer.replace(user_id, calendar_id, found_calendar, SECONDS_TO_WRITE):
            self.subscriptions.note_success(calendar_id, source)

    def start(self):
        """Starts the thread that reads what is due."""
        self._thread.start()

    def stop(self):
        """Stops the thread after the subscription it is busy with."""
        self._is_stopping.set()
        self._thread.join()

    def _run(self):
        """Works until stop() is called."""
        while not self._is_stopping.wait(SECONDS_BETWEEN_LOOKS):
            self.refresh_due()

    def refresh_due(self):
        """Reads every subscription that it is time for."""
        for calendar_id in self.subscriptions.list_due():
            if self._is_stopping.is_set():
                return
            try:
                self.refresh(calendar_id)
            except NotFound:
                continue  # It was deleted meanwhile.
            except Exception as error:  # One broken feed must not stop the others.
                self.subscriptions.note_problem(calendar_id, "server_error")
                log("subscription_failed", calendar=hide_id(calendar_id), error=type(error).__name__)
