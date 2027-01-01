"""What the service does by itself once a day."""

import threading

from .logjson import log

SECONDS_BETWEEN_RUNS = 24 * 60 * 60


class Housekeeping:
    """Runs on a thread of its own, at the start and then every day."""

    def __init__(self, events, trash, files, changes, answers, dav_objects):
        self.events = events
        self.trash = trash
        self.files = files
        self.changes = changes
        self.answers = answers
        self.dav_objects = dav_objects
        self._is_stopping = threading.Event()
        self._thread = threading.Thread(target=self._run_daily, daemon=True)

    def start(self):
        """Starts the thread."""
        self._thread.start()

    def stop(self):
        """Waits until a run that is busy has finished."""
        self._is_stopping.set()
        self._thread.join()

    def _run_daily(self):
        """Works until stop() is called."""
        while not self._is_stopping.is_set():
            self.run_once()
            self._is_stopping.wait(SECONDS_BETWEEN_RUNS)

    def run_once(self):
        """Does everything once. A failure is logged and tried again tomorrow."""
        try:
            series_count = self.events.instances.extend()
            indexed_events = self.events.index_missing()
            purged_events = self.trash.purge_old()
            # After the trash, whose events still needed their files.
            unused_files = self.files.forget_unused()
            self.changes.forget_old()
            self.answers.forget_old()
            self.dav_objects.forget_old_names()
        except Exception as error:  # The calls must keep working whatever happens here.
            log("housekeeping_failed", error=type(error).__name__)
            return
        log("housekeeping_done", extended_series=series_count, indexed_events=indexed_events,
            purged_events=purged_events, unused_files=unused_files)
