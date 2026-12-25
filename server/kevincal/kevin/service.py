"""What the calendar asks Kevin: an event from a sentence, a question, and what
went wrong in the app.

Nothing here is kept or logged, except for how often and how long.
"""

import datetime
import time

from ..logjson import log
from ..times import utc_to_clock
from . import KevinBusy, guard, prompts
from .line import KevinLine

# Shorter than the minute after which a proxy gives up on an answer.
TIMEOUT_SECONDS = 55

# Asking again for less time than this can't work out.
SHORTEST_ASK_SECONDS = 5
TRIES = 2


def utc_now():
    """Returns the moment it is now."""
    return datetime.datetime.now(datetime.UTC)


class CalendarKevin:
    """Asks Kevin, and checks what he says.

    asker is a LibreChatKevin, or None when the household has not set Kevin up."""

    def __init__(self, asker, chooser, metrics, clock=utc_now):
        self.asker = asker
        self.chooser = chooser
        self.metrics = metrics
        self.clock = clock
        self._line = KevinLine()

    def quick_add(self, sentence, time_zone, settings):
        """Returns the KevinDraft of the API for a sentence."""
        now = utc_to_clock(self.clock(), time_zone)
        prompt = prompts.quick_add_prompt(sentence, now, time_zone)
        request = guard.QuickAdd(sentence, now.date(), time_zone, settings.event_length_minutes)
        return self._ask("quick-add", prompt, lambda answer: guard.read_quick_add(answer, request))

    def ask(self, user_id, question, time_zone, settings):
        """Returns the KevinAnswer of the API for a question."""
        now = self.clock()
        events, free_times = self.chooser.choose(
            user_id, question, now, time_zone, settings.week_start)
        prompt = prompts.ask_prompt(
            question, utc_to_clock(now, time_zone), time_zone, events, free_times, settings.time_format)
        answer, used = self._ask(
            "ask", prompt, lambda answer: guard.read_answer(answer, question, len(events)))
        return {"answer": answer, "sources": [events[number - 1].instance for number in used]}

    def explain_report(self, report):
        """Returns a few lines about what went wrong, from the app's log."""
        prompt = prompts.crash_prompt(report, self.clock())
        own_words = "\n".join(report["lines"])
        return self._ask("crash", prompt, lambda answer: guard.read_explanation(answer, own_words))

    def _ask(self, feature, prompt, read):
        """Returns what read() makes of Kevin's answer, and counts how it went."""
        started_at = time.monotonic()
        result = "busy"
        try:
            if self.asker is None:
                raise KevinBusy("Kevin is not set up")
            answer = self._line.run(lambda seconds: self._ask_twice(prompt, read, seconds), TIMEOUT_SECONDS)
            result = "ok"
            return answer
        except KevinBusy as error:
            log("kevin_busy", feature=feature, reason=str(error))
            raise
        finally:
            self.metrics.increase("kevincal_kevin_requests_total", feature=feature, result=result)
            self.metrics.observe(
                "kevincal_kevin_request_seconds", time.monotonic() - started_at, feature=feature)

    def _ask_twice(self, prompt, read, seconds):
        """Asks once more when the first answer has another form than asked."""
        give_up_at = time.monotonic() + seconds
        for _try in range(TRIES):
            seconds_left = give_up_at - time.monotonic()
            if seconds_left < SHORTEST_ASK_SECONDS:
                raise KevinBusy("the answer took too long")
            answer = read(self.asker.ask(prompt, seconds_left))
            if answer is not None:
                return answer
        raise KevinBusy("the answer had another form")
