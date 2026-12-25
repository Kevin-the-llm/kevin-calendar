"""Tests for how the service talks to LibreChat."""

import io
import json
import unittest
import urllib.error

from kevincal.kevin import KevinBusy
from kevincal.kevin.client import LibreChatKevin

CONVERSATION = "c1"
HELPER = {"name": "calendar-helper", "preset": {"endpoint": "Ollama", "model": "kevin"}}


class Answer(io.BytesIO):
    """What urllib gives for a call that worked."""

    status = 200


class FakeLibreChat:
    """Answers the calls that LibreChat's own page makes."""

    def __init__(self):
        self.entries = [HELPER]
        self.is_writing_for = 1
        self.message = {"content": [{"type": "text", "text": {"value": "Friday"}}]}
        self.valid_token = "t1"
        self.sent = []
        self.timeouts = []

    def __call__(self, request, timeout):
        self.timeouts.append(timeout)
        path = request.full_url.removeprefix("https://chat.example.com")
        body = json.loads(request.data) if request.data else None
        self.sent.append((path, body))
        if path != "/api/auth/login" and request.get_header("Authorization") != f"Bearer {self.valid_token}":
            raise urllib.error.HTTPError(request.full_url, 401, "", {}, io.BytesIO())
        return Answer(json.dumps(self._answer(path)).encode())

    def _answer(self, path):
        if path == "/api/auth/login":
            return {"token": self.valid_token}
        if path == "/api/config":
            return {"modelSpecs": {"list": self.entries}}
        if path.startswith("/api/agents/chat/status/"):
            self.is_writing_for -= 1
            return {"active": self.is_writing_for >= 0}
        if path.startswith("/api/agents/chat/"):
            return {"conversationId": CONVERSATION}
        return [{"isCreatedByUser": True, "text": "?"}, self.message]


class ClientTest(unittest.TestCase):
    def setUp(self):
        self.now = 0
        self.librechat = FakeLibreChat()
        self.kevin = LibreChatKevin(
            "https://chat.example.com/", "calendar@example.com", "secret", self.librechat,
            sleep=self.sleep, clock=lambda: self.now)

    def sleep(self, seconds):
        self.now += seconds

    def paths(self):
        return [path for path, _body in self.librechat.sent]

    def test_asks_in_a_chat_that_is_not_kept(self):
        self.assertEqual(self.kevin.ask("When?", 60), "Friday")
        [question] = [body for path, body in self.librechat.sent if path == "/api/agents/chat/Ollama"]
        self.assertEqual((question["text"], question["model"], question["spec"]),
                         ("When?", "kevin", "calendar-helper"))
        self.assertTrue(question["isTemporary"])
        self.assertEqual(question["ephemeralAgent"], {"mcp": []})

    def test_signs_in_again_when_the_login_expired(self):
        self.kevin.ask("When?", 60)
        self.librechat.valid_token = "t2"
        self.kevin.ask("When?", 60)
        self.assertEqual(self.paths().count("/api/auth/login"), 2)
        self.assertEqual(self.paths().count("/api/config"), 1)

    def test_never_asks_an_entry_with_tools(self):
        for entries in ([], [{"name": "kevin"}], [{**HELPER, "mcpServers": ["home"]}]):
            with self.subTest(entries=entries):
                self.librechat.entries = entries
                with self.assertRaises(KevinBusy):
                    self.kevin.ask("When?", 60)
        self.assertFalse([path for path in self.paths() if path.startswith("/api/agents")])

    def test_no_answer_means_busy(self):
        for message, writing_for in [
            ({"content": [{"type": "error", "error": "out of memory"}]}, 0),
            ({"content": []}, 0),
            ({"isCreatedByUser": True, "text": "?"}, 0),
            (self.librechat.message, 100),
        ]:
            with self.subTest(message=message, writing_for=writing_for):
                self.librechat.message = message
                self.librechat.is_writing_for = writing_for
                with self.assertRaises(KevinBusy):
                    self.kevin.ask("When?", 60)

    def test_no_call_waits_longer_than_there_is_time(self):
        self.kevin.ask("When?", 10)
        self.assertEqual(self.librechat.timeouts, [10, 10, 10, 9, 8, 8])

    def test_a_slow_server_gets_no_more_calls_when_time_is_up(self):
        def answer_slowly(request, timeout):
            self.now += timeout
            return self.librechat(request, timeout)

        self.kevin = LibreChatKevin(
            "https://chat.example.com", "a@example.com", "secret", answer_slowly,
            sleep=self.sleep, clock=lambda: self.now)
        with self.assertRaises(KevinBusy):
            self.kevin.ask("When?", 55)
        self.assertEqual((self.now, self.paths()), (55, ["/api/auth/login", "/api/config"]))

    def test_a_server_that_is_down_means_busy(self):
        def refuse(_request, timeout):
            raise urllib.error.URLError("no route")

        self.kevin = LibreChatKevin("https://chat.example.com", "a@example.com", "secret", refuse)
        with self.assertRaises(KevinBusy):
            self.kevin.ask("When?", 60)


if __name__ == "__main__":
    unittest.main()
