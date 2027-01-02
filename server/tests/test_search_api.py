"""Tests for the search, through the calls."""

import datetime
import unittest
import urllib.parse
import uuid

from test_calendar_api import CalendarApiTestCase


def day_from_now(days):
    """Returns the day this many days from now, like 2027-01-04."""
    return (datetime.date.today() + datetime.timedelta(days=days)).isoformat()


class SearchApiTest(CalendarApiTestCase):
    def make(self, title, days=7, **fields):
        """Makes an event of an hour, this many days from now."""
        day = day_from_now(days)
        times = {"start": f"{day}T12:00", "end": f"{day}T13:00"}
        return self.make_event(id=str(uuid.uuid4()), title=title, **{**times, **fields})

    def search(self, words, **filters):
        """Returns the titles of (upcoming, earlier)."""
        query = urllib.parse.urlencode({"q": words, **filters})
        answer = self.call_ok("GET", f"/v1/search?{query}", schema="SearchResults")
        return tuple([instance["title"] for instance in answer[part]] for part in ("upcoming", "earlier"))

    def test_finds_every_word_in_any_field(self):
        self.make("Lunch with Zoé", location="Café Central", description="Bring the chocolates")
        for words in ["lunch", "LUNCH zoe", "cafe lun", "chocolat", "Zoé, café!", "l", "lunch z"]:
            with self.subTest(words=words):
                self.assertEqual(self.search(words), (["Lunch with Zoé"], []))
        for words in ["dinner", "lunch dinner", "unch", "chocolatine", "n", "", "?!"]:
            with self.subTest(words=words):
                self.assertEqual(self.search(words), ([], []))

    def test_finds_formatted_words(self):
        self.make("Exam", description="Bring _a pen_, **two** _rulers_ and snake_case")
        for words in ["pen", "two", "rulers", "a", "case", "snake_case"]:
            with self.subTest(words=words):
                self.assertEqual(self.search(words), (["Exam"], []))

    def test_finds_words_that_have_no_spaces_between_them(self):
        self.make("東京の会議")
        self.assertEqual(self.search("会議"), (["東京の会議"], []))

    def test_puts_the_nearest_first(self):
        self.make("Swim, later", days=9)
        self.make("Swim, soon", days=2)
        self.make("Swim, long ago", days=-40)
        self.make("Swim, just now", days=-2)
        self.assertEqual(
            self.search("swim"), (["Swim, soon", "Swim, later"], ["Swim, just now", "Swim, long ago"]))

    def test_a_repeating_event_is_there_once_on_each_side(self):
        self.make("Standup", days=-10, rrule="FREQ=DAILY")
        answer = self.call_ok("GET", "/v1/search?q=standup", schema="SearchResults")
        [next_time], [last_time] = answer["upcoming"], answer["earlier"]
        self.assertLess(last_time["start"], next_time["start"])
        self.assertEqual(next_time["series_id"], next_time["event_id"])
        self.assertIsNotNone(next_time["recurrence_id"])

    def test_can_be_limited_to_days_and_a_calendar(self):
        self.make("Swim, soon", days=2)
        self.make("Swim, later", days=9)
        self.make("Holiday to swim", all_day=True, start=day_from_now(5), end=day_from_now(6))
        self.assertEqual(self.search("swim", to=day_from_now(5)), (["Swim, soon"], []))
        after = {"from": day_from_now(6)}
        self.assertEqual(self.search("swim", **after), (["Swim, later"], []))
        self.assertEqual(len(self.search("swim", calendar=self.calendar_id)[0]), 3)
        self.assertEqual(self.search("swim", calendar="c_other"), ([], []))

    def test_follows_changes_and_deletes(self):
        event = self.make("Dentist")
        path = f"/v1/events/{event['id']}"
        self.call_ok("PATCH", path, {"base_revision": 1, "title": "Doctor"}, schema="Event")
        self.assertEqual(self.search("dentist"), ([], []))
        self.assertEqual(self.search("doctor"), (["Doctor"], []))
        self.call_ok("DELETE", path)
        self.assertEqual(self.search("doctor"), ([], []))

    def test_events_from_before_the_search_are_added_to_it(self):
        self.make("Dentist")
        database = self.service.services.database
        database.execute("DELETE FROM event_numbers")
        self.assertEqual(database.rows("SELECT rowid FROM event_words"), [])
        self.assertEqual(self.search("dentist"), ([], []))
        events = self.service.services.events
        self.assertEqual((events.index_missing(), events.index_missing()), (1, 0))
        self.assertEqual(self.search("dentist"), (["Dentist"], []))

    def test_wrong_searches_are_refused(self):
        for query in ["", "?q=a&q=b", "?q=" + "a" * 201, "?q=a&from=soon"]:
            with self.subTest(query=query[:20]):
                self.assert_refused(400, "GET", "/v1/search" + query)


if __name__ == "__main__":
    unittest.main()
