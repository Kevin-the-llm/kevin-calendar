"""Tests for the tasks that the calendar shows from Kevin Tasks."""

import io
import json
import unittest
import urllib.error

from test_api import ApiTestCase

from kevincal.kevin_tasks import KevinTasks
from kevincal.main import make_kevin_tasks

URL = "https://tasks-service.example.com"
WEBSITE = "https://tasks.example.com"
JANUARY = "/v1/tasks?from=2027-01-01&to=2027-02-01"
TASK_ID = "3c8a1f77-2f0e-4d2b-8a51-7e1b6f9d4c20"
COPY_ID = "6f1c0d52-3b7e-4a55-9a0e-2f4b8c7d1e90"
OFF = {"is_on": False, "website": None, "tasks": []}


def make_answer(**changes):
    """Returns a task as Kevin Tasks answers it."""
    task = {
        "id": "t1",
        "title": "Send the form",
        "list_title": "My Tasks",
        "date": "2027-01-04",
        "time": "18:00",
        "deadline": None,
    }
    return task | changes


class FakeKevinTasks:
    """Answers in place of urllib, and keeps the last call."""

    def __init__(self):
        self.answer = {"tasks": [make_answer()]}
        self.failure = None
        self.request = None

    def __call__(self, request, timeout):
        self.request = request
        if self.failure is not None:
            raise self.failure
        return io.BytesIO(json.dumps(self.answer).encode())


class TasksTestCase(ApiTestCase):
    """A calendar with a made-up Kevin Tasks."""

    def setUp(self):
        super().setUp()
        self.fake_tasks = FakeKevinTasks()
        self.service.services.kevin_tasks = KevinTasks(URL, "s3cret", WEBSITE, self.fake_tasks)


class TasksTest(TasksTestCase):
    def get_january(self, **options):
        status, body = self.service.call("GET", JANUARY, **options)
        self.assertEqual(status, 200)
        self.assert_matches_schema(body, "DayTasks")
        return body

    def test_shows_the_tasks_of_the_person_who_is_signed_in(self):
        body = self.get_january()
        shown_task = {"id": "t1", "title": "Send the form", "date": "2027-01-04", "time": "18:00"}
        self.assertEqual(body, {"is_on": True, "website": WEBSITE, "tasks": [shown_task]})
        # The day after the last one here is the last one there.
        self.assertEqual(
            self.fake_tasks.request.full_url, f"{URL}/v1/service/tasks?from=2027-01-01&to=2027-01-31")
        self.assertEqual(self.fake_tasks.request.get_header("X-user-email"), "alex@example.com")
        self.assertEqual(self.fake_tasks.request.get_header("X-mcp-secret"), "s3cret")
        self.get_january(token="sam")
        self.assertEqual(self.fake_tasks.request.get_header("X-user-email"), "sam@example.com")

    def test_is_off_without_kevin_tasks(self):
        self.service.services.kevin_tasks = None
        self.assertEqual(self.get_january(), OFF)

    def test_is_off_while_kevin_tasks_is_down(self):
        refusal = urllib.error.HTTPError(URL, 500, "", {}, io.BytesIO())
        for failure in (refusal, TimeoutError(), urllib.error.URLError("down")):
            with self.subTest(failure=type(failure).__name__):
                self.fake_tasks.failure = failure
                self.assertEqual(self.get_january(), OFF)

    def test_is_off_for_an_answer_that_is_something_else(self):
        answers = (
            [],
            {"tasks": None},
            {"tasks": ["odd"]},
            {"tasks": [{"id": "t1"}]},
            {"tasks": [make_answer(date=None)]},
            {"tasks": [make_answer(time="soon")]},
            {"tasks": [make_answer(title=5)]},
        )
        for answer in answers:
            with self.subTest(answer=answer):
                self.fake_tasks.answer = answer
                self.assertEqual(self.get_january(), OFF)

    def test_writes_days_and_times_the_way_the_app_reads_them(self):
        self.fake_tasks.answer = {"tasks": [make_answer(date="20270104", time="9:30")]}
        [task] = self.get_january()["tasks"]
        self.assertEqual((task["date"], task["time"]), ("2027-01-04", "09:30"))

    def test_refuses_too_many_days(self):
        status, _body = self.service.call("GET", "/v1/tasks?from=2027-01-01&to=2027-03-05")
        self.assertEqual(status, 400)

    def test_never_logs_a_title(self):
        self.get_january()
        self.assertNotIn("Send the form", self.log_output.getvalue())

    def test_the_switch_starts_on_and_is_kept(self):
        self.assertIs(self.service.call("GET", "/v1/settings")[1]["show_tasks"], True)
        self.service.call("PUT", "/v1/settings", {"show_tasks": False})
        self.assertIs(self.service.call("GET", "/v1/settings")[1]["show_tasks"], False)


class ChangingTasksTest(TasksTestCase):
    """Adds, finishes and reopens tasks."""

    def send(self, path, body=None):
        return self.service.call("POST", path, body, headers={"Idempotency-Key": "key-1"})

    def assert_asked(self, path, body):
        """Checks the call that Kevin Tasks got."""
        request = self.fake_tasks.request
        self.assertEqual((request.get_method(), request.full_url), ("POST", URL + path))
        self.assertEqual(json.loads(request.data), body)
        self.assertEqual(request.get_header("X-user-email"), "alex@example.com")
        self.assertEqual(request.get_header("Idempotency-key"), "key-1")

    def test_adds_a_task(self):
        self.fake_tasks.answer = make_answer()
        new_task = {"title": "Send the form", "date": "2027-01-04", "time": "18:00", "notes": "By post"}
        status, task = self.send("/v1/tasks", new_task)
        self.assertEqual(status, 201)
        self.assert_matches_schema(task, "DayTask")
        self.assert_asked("/v1/service/tasks", new_task)

    def test_finishes_a_task_and_opens_it_again(self):
        self.fake_tasks.answer = {"tasks": [{"id": COPY_ID}, {"id": TASK_ID}]}
        status, answer = self.send(f"/v1/tasks/{TASK_ID}/finish", {"date": "2027-01-04"})
        self.assertEqual((status, answer), (200, {"finished_id": COPY_ID}))
        self.assert_matches_schema(answer, "FinishedTask")
        self.assert_asked(f"/v1/service/tasks/{TASK_ID}/complete", {"date": "2027-01-04"})

        self.assertEqual(self.send(f"/v1/tasks/{COPY_ID}/reopen"), (200, {"ok": True}))
        self.assert_asked(f"/v1/service/tasks/{COPY_ID}/reopen", {})

    def test_refuses_what_is_no_task(self):
        for body in ({"title": "Milk"}, {"title": " ", "date": "2027-01-04"},
                     {"title": "Milk", "date": "2027-01-04", "time": "25:00"}):
            with self.subTest(body=body):
                self.assertEqual(self.send("/v1/tasks", body)[0], 400)
        self.assertEqual(self.send("/v1/tasks/%2E%2E/finish", {"date": "2027-01-04"})[0], 400)
        self.assertIsNone(self.fake_tasks.request)

    def test_says_why_a_change_failed(self):
        changes = (
            ("/v1/tasks", {"title": "Milk", "date": "2027-01-04"}),
            (f"/v1/tasks/{TASK_ID}/finish", {"date": "2027-01-04"}),
            (f"/v1/tasks/{TASK_ID}/reopen", None),
        )
        for path, body in changes:
            with self.subTest(path=path):
                self.fake_tasks.failure = TimeoutError()
                status, answer = self.send(path, body)
                self.assertEqual((status, answer["code"]), (503, "tasks_down"))
                self.fake_tasks.failure = urllib.error.HTTPError(URL, 404, "", {}, io.BytesIO())
                self.assertEqual(self.send(path, body)[0], 404)

    def test_there_is_nothing_to_change_without_kevin_tasks(self):
        self.service.services.kevin_tasks = None
        self.assertEqual(self.send(f"/v1/tasks/{TASK_ID}/finish", {"date": "2027-01-04"})[0], 404)


class SettingsOfTheServiceTest(unittest.TestCase):
    def test_needs_an_address_and_a_secret(self):
        self.assertIsNone(make_kevin_tasks({}))
        self.assertIsNone(make_kevin_tasks({"KEVINCAL_TASKS_URL": URL}))
        self.assertIsNone(make_kevin_tasks({"KEVINCAL_TASKS_SECRET": "s3cret"}))

    def test_the_secret_only_goes_to_a_safe_address(self):
        with self.assertRaises(ValueError):
            make_kevin_tasks({"KEVINCAL_TASKS_URL": "http://tasks", "KEVINCAL_TASKS_SECRET": "s3cret"})

    def test_the_website_must_be_https(self):
        environment = {"KEVINCAL_TASKS_URL": URL, "KEVINCAL_TASKS_SECRET": "s3cret"}
        self.assertIsNone(make_kevin_tasks(environment).website)
        with self.assertRaises(SystemExit):
            make_kevin_tasks({**environment, "KEVINCAL_TASKS_WEBSITE": "javascript:alert(1)"})


if __name__ == "__main__":
    unittest.main()
