"""Tests for the trash, through the calls."""

import time
import unittest

from service_for_tests import SAM, run_housekeeping
from test_calendar_api import LUNCH_ID, TRIP_ID
from test_series_api import SERIES_PATH, SeriesTestCase

THIRTY_ONE_DAYS = 31 * 24 * 60 * 60


class TrashTestCase(SeriesTestCase):
    """The sync on four Mondays, and a lunch."""

    def setUp(self):
        super().setUp()
        self.make_event(event_id=TRIP_ID)

    def list_trash(self, token="alex"):
        """Returns (title, event id, recurrence id) of each item."""
        found = []
        for item in self.call_ok("GET", "/v1/trash", schema="Trash", token=token)["items"]:
            instance = item["instance"]
            found.append((instance["title"], instance["event_id"], instance["recurrence_id"]))
        return found

    def delete_trip(self):
        self.call_ok("DELETE", f"/v1/events/{TRIP_ID}")

    def let_time_pass(self):
        """Makes everything in the trash 31 days older."""
        for table in ("events", "deleted_occurrences"):
            self.service.database.execute(
                f"UPDATE {table} SET deleted_at = deleted_at - ?", (THIRTY_ONE_DAYS,))

    def is_kept(self, event_id):
        """Returns whether the store still has an event, deleted or not."""
        row = self.service.database.row("SELECT 1 FROM events WHERE id = ?", (event_id,))
        return row is not None


class TrashTest(TrashTestCase):
    def test_a_deleted_event_is_in_the_trash_until_it_is_restored(self):
        self.assertEqual(self.list_trash(), [])
        self.delete_trip()
        [item] = self.call_ok("GET", "/v1/trash", schema="Trash")["items"]
        self.assertEqual(item["instance"]["start"], "2026-12-26T11:30:00Z")
        self.assertEqual(item["deleted_at"][:4], time.strftime("%Y", time.gmtime()))
        self.call_ok("POST", f"/v1/events/{TRIP_ID}/restore")
        self.assertEqual(self.list_trash(), [])

    def test_the_last_deleted_is_first(self):
        self.delete_trip()
        self.service.database.execute("UPDATE events SET deleted_at = deleted_at - 10 WHERE id = ?", (TRIP_ID,))
        self.delete("all", "2027-01-04T09:00")
        self.assertEqual(self.list_trash(), [("Sync", LUNCH_ID, None), ("Lunch", TRIP_ID, None)])

    def test_an_event_can_be_removed_for_good(self):
        self.assert_refused(404, "DELETE", f"/v1/trash/{TRIP_ID}")
        self.delete_trip()
        self.call_ok("DELETE", f"/v1/trash/{TRIP_ID}", schema="Done")
        self.assertEqual(self.list_trash(), [])
        self.assert_refused(404, "POST", f"/v1/events/{TRIP_ID}/restore")
        self.assertFalse(self.is_kept(TRIP_ID))

    def test_the_trash_can_be_emptied(self):
        self.delete_trip()
        self.delete("this", "2027-01-11T09:00")
        self.call_ok("DELETE", "/v1/trash", schema="Done")
        self.assertEqual(self.list_trash(), [])
        self.assertEqual(len(self.list_occurrences()), 3)

    def test_after_30_days_it_is_gone(self):
        self.delete_trip()
        self.delete("this", "2027-01-11T09:00")
        run_housekeeping(self.service)
        self.assertEqual(len(self.list_trash()), 2)
        self.let_time_pass()
        self.assertEqual(self.list_trash(), [])
        run_housekeeping(self.service)
        self.assertFalse(self.is_kept(TRIP_ID))
        self.assertEqual(len(self.list_occurrences()), 3)


class DeletedOccurrencesTest(TrashTestCase):
    def test_one_occurrence_can_be_restored(self):
        self.delete("this", "2027-01-11T09:00")
        self.assertEqual(self.list_trash(), [("Sync", LUNCH_ID, "2027-01-11T09:00")])
        self.call_ok("POST", SERIES_PATH + "/restore?at=2027-01-11T09:00")
        self.assertEqual(self.list_trash(), [])
        self.assertEqual(len(self.list_occurrences()), 4)

    def test_deleted_occurrences_move_along_with_their_series(self):
        self.delete("this", "2027-01-11T09:00")
        self.delete("this", "2027-01-18T09:00")
        self.change("all", "2027-01-04T09:00", 3, start="2027-01-11T09:00", end="2027-01-11T10:00")
        recurrence_ids = [recurrence_id for _title, _id, recurrence_id in self.list_trash()]
        self.assertEqual(recurrence_ids, ["2027-01-18T09:00", "2027-01-25T09:00"])

    def test_deleted_occurrences_go_to_the_series_that_starts_there(self):
        self.delete("this", "2027-01-18T09:00")
        later_series = self.change("following", "2027-01-11T09:00", 2, title="Later")
        self.assertEqual(self.list_trash(), [("Later", later_series["id"], "2027-01-18T09:00")])

    def test_what_would_not_come_back_is_left_out(self):
        self.delete("this", "2027-01-18T09:00")
        self.delete("following", "2027-01-11T09:00")
        self.assertEqual(self.list_trash(), [])

    def test_a_deleted_series_is_one_item(self):
        changed = self.change("this", "2027-01-11T09:00", title="Changed")
        self.call_ok("DELETE", f"/v1/events/{changed['id']}")
        self.delete("this", "2027-01-18T09:00")
        self.assertEqual(len(self.list_trash()), 2)
        self.delete("all", "2027-01-04T09:00")
        self.assertEqual(self.list_trash(), [("Sync", LUNCH_ID, None)])

    def test_the_original_stays_away_when_a_changed_occurrence_is_gone(self):
        changed = self.change("this", "2027-01-11T09:00", title="Changed")
        self.call_ok("DELETE", f"/v1/events/{changed['id']}")
        self.call_ok("DELETE", f"/v1/trash/{changed['id']}")
        self.change("all", "2027-01-04T09:00", title="Renamed")
        self.assertEqual([title for title, _start in self.list_occurrences()], ["Renamed"] * 3)


class SharedTrashTest(TrashTestCase):
    def share(self, role):
        """Gives Sam a role in Alex's calendar."""
        self.call_ok("GET", "/v1/me", token="sam")
        self.call_ok("PUT", f"/v1/calendars/{self.calendar_id}/shares", {"user_id": SAM.id, "role": role})

    def test_only_who_may_change_an_event_finds_it(self):
        self.delete_trip()
        self.assertEqual(self.list_trash("sam"), [])
        self.share("read")
        self.assertEqual(self.list_trash("sam"), [])
        self.assert_refused(404, "DELETE", f"/v1/trash/{TRIP_ID}", token="sam")
        self.share("write")
        self.assertEqual(self.list_trash("sam"), [("Lunch", TRIP_ID, None)])

    def test_a_private_event_stays_out_of_others_trash(self):
        self.share("write")
        self.call_ok("PATCH", f"/v1/events/{TRIP_ID}", {"base_revision": 1, "visibility": "private"})
        self.delete_trip()
        self.assertEqual(self.list_trash("sam"), [])
        self.call_ok("DELETE", "/v1/trash", token="sam")
        self.assertEqual(len(self.list_trash()), 1)


if __name__ == "__main__":
    unittest.main()
