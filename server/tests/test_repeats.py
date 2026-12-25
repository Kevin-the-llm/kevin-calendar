"""Tests for repeat rules, with the examples that the app's demo is tested with too."""

import datetime
import json
import pathlib
import unittest

from kevincal import repeats
from kevincal.models import Event

EXAMPLES = pathlib.Path(__file__).parents[2] / "shared" / "fixtures" / "repeats.json"


def make_series(start, rrule):
    """Makes an event without a length."""
    return Event(id="1", calendar_id="c", all_day="T" not in start, start=start, end=start, rrule=rrule)


class RepeatsTest(unittest.TestCase):
    def test_the_shared_examples(self):
        for example in json.loads(EXAMPLES.read_text()):
            with self.subTest(example["name"]):
                series = make_series(example["start"], example["rrule"])
                last_day = datetime.date.fromisoformat(example["until"])
                self.assertEqual(repeats.list_occurrences(series, last_day), example["occurrences"])

    def test_only_a_real_occurrence_is_one(self):
        series = make_series("2026-12-28T09:00", "FREQ=WEEKLY;BYDAY=MO")
        for recurrence_id, is_occurrence in [
            ("2026-12-28T09:00", True),
            ("2027-01-04T09:00", True),
            ("2027-01-04T10:00", False),
            ("2027-01-05T09:00", False),
            ("2027-01-04", False),
            ("tomorrow", False),
        ]:
            with self.subTest(recurrence_id):
                self.assertEqual(repeats.is_by_rule(series, recurrence_id), is_occurrence)

    def test_a_rule_can_be_split(self):
        rule = "FREQ=DAILY;COUNT=10"
        series = make_series("2026-12-28T09:00", rule)
        self.assertEqual(repeats.end_before(series, "2027-01-01T09:00"), "FREQ=DAILY;UNTIL=20261231")
        twice_a_day = make_series("2026-12-28T09:00", "FREQ=DAILY;BYHOUR=9,21")
        self.assertEqual(
            repeats.end_before(twice_a_day, "2026-12-29T21:00"), "FREQ=DAILY;BYHOUR=9,21;COUNT=3")
        self.assertEqual(repeats.without_first(rule, 4), "FREQ=DAILY;COUNT=6")
        self.assertEqual(repeats.without_first("FREQ=DAILY", 4), "FREQ=DAILY")


if __name__ == "__main__":
    unittest.main()
