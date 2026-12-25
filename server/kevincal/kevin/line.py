"""Lets one question at a time through to Kevin.

He runs on one graphics card, which the household's chat uses too. Every question
is one that a person is waiting for, so there is only one line.
"""

import threading
import time

from . import KevinBusy

MOST_WAITING = 4


class KevinLine:
    """Runs one function at a time, for at most a few who wait."""

    def __init__(self, most_waiting=MOST_WAITING):
        # The one who is answered has a place too.
        self._places = threading.BoundedSemaphore(most_waiting + 1)
        self._turn = threading.Lock()

    def run(self, ask, timeout_seconds):
        """Returns ask(seconds left) once it is this caller's turn."""
        give_up_at = time.monotonic() + timeout_seconds
        if not self._places.acquire(blocking=False):
            raise KevinBusy("too many are waiting")
        try:
            if not self._turn.acquire(timeout=timeout_seconds):
                raise KevinBusy("the wait took too long")
            try:
                return ask(give_up_at - time.monotonic())
            finally:
                self._turn.release()
        finally:
            self._places.release()
