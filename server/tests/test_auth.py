"""The login check against LibreChat."""

import contextlib
import io
import json
import unittest
import urllib.error

from kevincal.api.auth import LibreChatAuth, LoginCheckDown, check_chat_url, parse_owners
from kevincal.models import Person


class FakeLibreChat:
    """Stands in for the function that opens a URL."""

    def __init__(self, answer):
        self.answer = answer
        self.requests = []

    def __call__(self, request, timeout):
        self.requests.append(request)
        if isinstance(self.answer, Exception):
            raise self.answer
        return io.BytesIO(json.dumps(self.answer).encode())


def http_error(status):
    """Makes the error urllib raises for a status."""
    return urllib.error.HTTPError("https://chat.example.com", status, "", {}, None)


class AuthTest(unittest.TestCase):
    def setUp(self):
        self.now = 0
        capture = contextlib.redirect_stdout(io.StringIO())
        capture.__enter__()
        self.addCleanup(capture.__exit__, None, None, None)

    def make_auth(self, librechat):
        """Makes the check with Alex as the only owner."""
        return LibreChatAuth(
            "https://chat.example.com/", frozenset({"alex@example.com"}), librechat,
            clock=lambda: self.now)

    def test_an_owner_gets_in(self):
        librechat = FakeLibreChat({"email": "Alex@Example.com", "name": "Alex"})
        person = self.make_auth(librechat).person_for("token")
        self.assertEqual(person, Person("u_alex@example.com", "Alex"))
        self.assertEqual(librechat.requests[0].full_url, "https://chat.example.com/api/user")

    def test_a_login_that_is_not_listed_gets_nothing(self):
        librechat = FakeLibreChat({"email": "alex@elsewhere.example", "name": "Alex"})
        self.assertIsNone(self.make_auth(librechat).person_for("token"))

    def test_a_refused_login_is_nobody(self):
        self.assertIsNone(self.make_auth(FakeLibreChat(http_error(401))).person_for("token"))

    def test_trouble_at_librechat_is_not_a_refusal(self):
        for trouble in (http_error(502), TimeoutError(), ["not", "a", "user"]):
            with self.subTest(trouble=trouble), self.assertRaises(LoginCheckDown):
                self.make_auth(FakeLibreChat(trouble)).person_for("token")

    def test_a_good_login_is_asked_about_once_a_minute(self):
        librechat = FakeLibreChat({"email": "alex@example.com"})
        auth = self.make_auth(librechat)
        auth.person_for("token")
        self.now = 59
        auth.person_for("token")
        self.assertEqual(len(librechat.requests), 1)
        self.now = 60
        auth.person_for("token")
        self.assertEqual(len(librechat.requests), 2)

    def test_the_owners_list_takes_whole_addresses_only(self):
        self.assertEqual(parse_owners(" Alex@example.com, ,sam@example.com"),
                         {"alex@example.com", "sam@example.com"})
        with self.assertRaises(ValueError):
            parse_owners("alex")

    def test_the_token_never_goes_over_plain_http_outside_the_cluster(self):
        check_chat_url("https://chat.example.com")
        check_chat_url("http://librechat.kevin.svc.cluster.local:3080")
        for chat_url in ("http://chat.example.com", "ftp://chat.example.com", "chat.example.com"):
            with self.subTest(chat_url=chat_url), self.assertRaises(ValueError):
                check_chat_url(chat_url)


if __name__ == "__main__":
    unittest.main()
