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
TASK_ID = "6f1c0d52-3b7e-4a55-9a0e-2f4b8c7d1e90"
TASK_PATH = f"/v1/tasks/{TASK_ID}"
KEY = {"Idempotency-Key": "key-1"}
JANUARY = "/v1/tasks?from=2027-01-01&to=2027-02-01"
OFF = {"is_on": False, "can_change": False, "website": None, "tasks": []}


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


class TasksTest(ApiTestCase):
    def setUp(self):
        super().setUp()
        self.fake_tasks = FakeKevinTasks()
        self.service.services.kevin_tasks = KevinTasks(URL, "s3cret", WEBSITE, self.fake_tasks)

    def get_january(self, **options):
        status, body = self.service.call("GET", JANUARY, **options)
        self.assertEqual(status, 200)
        self.assert_matches_schema(body, "DayTasks")
        return body

    def test_shows_the_tasks_of_the_person_who_is_signed_in(self):
        body = self.get_january()
        shown_task = {"id": "t1", "title": "Send the form", "date": "2027-01-04", "time": "18:00"}
        self.assertEqual(body, {
            "is_on": True, "can_change": True, "website": WEBSITE, "tasks": [shown_task]})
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


def make_refusal(status, message):
    """Returns an error as urllib raises it for an answer of Kevin Tasks."""
    return urllib.error.HTTPError(
        URL, status, "", {}, io.BytesIO(json.dumps({"error": message}).encode()))


class ChangeTasksTest(ApiTestCase):
    def setUp(self):
        super().setUp()
        self.fake_tasks = FakeKevinTasks()
        self.fake_tasks.answer = make_answer()
        self.service.services.kevin_tasks = KevinTasks(URL, "s3cret", WEBSITE, self.fake_tasks)

    def change(self, method, path, body=None, headers=KEY):
        return self.service.call(method, path, body, headers=headers)

    def list_changes(self):
        """Returns a good call of each kind."""
        move = {"date": "2027-01-04", "time": "18:00"}
        return [
            ("POST", "/v1/tasks", {"title": "Send the form", **move}),
            ("PATCH", TASK_PATH, move),
            ("POST", f"{TASK_PATH}/finish", {"date": "2027-01-04"}),
            ("POST", f"{TASK_PATH}/reopen", {}),
        ]

    def assert_asked(self, method, path, body):
        """Checks the call that Kevin Tasks got."""
        request = self.fake_tasks.request
        self.assertEqual((request.get_method(), request.full_url), (method, URL + path))
        self.assertEqual(json.loads(request.data), body)
        self.assertEqual(request.get_header("X-user-email"), "alex@example.com")
        self.assertEqual(request.get_header("X-mcp-secret"), "s3cret")
        self.assertEqual(request.get_header("Idempotency-key"), "key-1")

    def test_adds_a_task(self):
        body = {"title": " Send the form ", "date": "2027-01-04", "time": "18:00"}
        status, task = self.change("POST", "/v1/tasks", body)
        self.assertEqual(status, 201)
        self.assert_matches_schema(task, "DayTask")
        self.assert_asked("POST", "/v1/service/tasks", {**body, "title": "Send the form"})

    def test_moves_a_task(self):
        body = {"date": "2027-01-05", "time": None}
        self.fake_tasks.answer = make_answer(**body)
        status, task = self.change("PATCH", TASK_PATH, body)
        self.assertEqual((status, task["date"], task["time"]), (200, "2027-01-05", None))
        self.assert_asked("PATCH", f"/v1/service/tasks/{TASK_ID}", body)

    def test_finishing_answers_what_undoes_it(self):
        self.fake_tasks.answer = {"tasks": [{"id": "copy"}, {"id": TASK_ID}]}
        status, answer = self.change("POST", f"{TASK_PATH}/finish", {"date": "2027-01-04"})
        self.assertEqual((status, answer), (200, {"finished_id": "copy"}))
        self.assert_asked(
            "POST", f"/v1/service/tasks/{TASK_ID}/complete", {"date": "2027-01-04"})

    def test_reopens_a_task(self):
        self.assertEqual(self.change("POST", f"{TASK_PATH}/reopen"), (200, {}))
        self.assert_asked("POST", f"/v1/service/tasks/{TASK_ID}/reopen", {})

    def test_refuses_what_makes_no_sense(self):
        for method, path, body in (
                ("POST", "/v1/tasks", {"title": " ", "date": "2027-01-04", "time": None}),
                ("POST", "/v1/tasks", {"title": "Form", "time": None}),
                ("PATCH", TASK_PATH, {"date": "2027-01-04"}),
                ("PATCH", TASK_PATH, {"date": "2027-01-04", "time": "9:30"}),
                ("PATCH", "/v1/tasks/..%2Flists", {"date": "2027-01-04", "time": None}),
                ("POST", f"{TASK_PATH}/finish", {"date": None})):
            with self.subTest(path=path, body=body):
                self.assertEqual(self.change(method, path, body)[0], 400)
        self.assertIsNone(self.fake_tasks.request)

    def test_every_change_needs_a_key(self):
        for method, path, body in self.list_changes():
            with self.subTest(path=path):
                self.assertEqual(self.change(method, path, body, headers=None)[0], 400)
        self.assertIsNone(self.fake_tasks.request)

    def test_says_what_went_wrong_at_kevin_tasks(self):
        for failure, expected in (
                (make_refusal(409, "There is no room for more."), (400, None)),
                (make_refusal(401, "sign in again"), (503, "tasks_down")),
                (make_refusal(500, "broken"), (503, "tasks_down")),
                (TimeoutError(), (503, "tasks_down"))):
            self.fake_tasks.failure = failure
            with self.subTest(failure=str(failure)):
                status, answer = self.change("PATCH", TASK_PATH, {"date": "2027-01-04", "time": None})
                self.assertEqual((status, answer.get("code")), expected)
        self.fake_tasks.failure = make_refusal(409, "There is no room for more.")
        _status, answer = self.change("PATCH", TASK_PATH, {"date": "2027-01-04", "time": None})
        self.assertEqual(answer["error"], "There is no room for more.")

    def test_a_task_that_is_gone(self):
        for method, path, body in self.list_changes()[1:]:
            self.fake_tasks.failure = make_refusal(404, "not found")
            with self.subTest(path=path):
                status, answer = self.change(method, path, body)
                self.assertEqual((status, answer["code"]), (404, "no_such_task"))

    def test_somebody_who_never_opened_kevin_tasks_is_told_so(self):
        self.fake_tasks.failure = make_refusal(404, "not found")
        status, answer = self.change(*self.list_changes()[0])
        self.assertEqual((status, answer["code"]), (403, "tasks_not_used"))

    def test_an_answer_that_is_something_else(self):
        for method, path, body in self.list_changes()[:3]:
            self.fake_tasks.answer = {"tasks": []}
            with self.subTest(path=path):
                self.assertEqual(self.change(method, path, body)[0], 503)

    def test_a_home_without_kevin_tasks_changes_none(self):
        self.service.services.kevin_tasks = None
        for method, path, body in self.list_changes():
            with self.subTest(path=path):
                self.assertEqual(self.change(method, path, body)[0], 404)

    def test_never_logs_a_title(self):
        self.change(*self.list_changes()[0])
        self.assertNotIn("Send the form", self.log_output.getvalue())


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
