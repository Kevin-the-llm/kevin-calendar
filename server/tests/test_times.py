"""Tests for clock times and time zones."""

import datetime
import unittest

from kevincal.times import clock_to_utc, list_offsets


class ClockToUtcTest(unittest.TestCase):
    def test_summer_and_winter(self):
        self.assertEqual(clock_to_utc("2026-12-25T14:00", "Europe/Paris"), "2026-12-25T13:00:00Z")
        self.assertEqual(clock_to_utc("2026-07-14T14:00", "Europe/Paris"), "2026-07-14T12:00:00Z")

    def test_a_skipped_time_moves_forward(self):
        # At 02:00 on this day the clocks went to 03:00.
        self.assertEqual(clock_to_utc("2026-03-29T02:30", "Europe/Paris"), "2026-03-29T01:30:00Z")
        self.assertEqual(clock_to_utc("2026-03-29T03:30", "Europe/Paris"), "2026-03-29T01:30:00Z")

    def test_a_time_that_comes_twice_is_the_first_one(self):
        self.assertEqual(clock_to_utc("2026-10-25T02:30", "Europe/Paris"), "2026-10-25T00:30:00Z")


class ListOffsetsTest(unittest.TestCase):
    def test_a_year_in_paris(self):
        offsets = list_offsets("Europe/Paris", datetime.date(2026, 1, 1), datetime.date(2027, 1, 1))
        self.assertEqual(offsets, [
            {"from": "2026-01-01T00:00:00Z", "offset_minutes": 60},
            {"from": "2026-03-29T01:00:00Z", "offset_minutes": 120},
            {"from": "2026-10-25T01:00:00Z", "offset_minutes": 60},
        ])

    def test_a_zone_without_changes(self):
        offsets = list_offsets("Asia/Kolkata", datetime.date(2026, 1, 1), datetime.date(2030, 1, 1))
        self.assertEqual(offsets, [{"from": "2026-01-01T00:00:00Z", "offset_minutes": 330}])


if __name__ == "__main__":
    unittest.main()
