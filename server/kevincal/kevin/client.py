"""Asks Kevin through LibreChat's `calendar-helper` entry.

Taken over from kevin-email's kevin/client.py. Keep the two in step:

- The entry must be one without tools. The server adds an entry's tools whatever
  the client asks for, so without such an entry nothing is asked at all.
- The chat is temporary, so nobody's events stay in a list of chats.
- The answer is not streamed: ask, look every second whether it is done, then
  read the conversation.

The service signs in as a LibreChat user of its own. There is no cloud model to
fall back on, and there never will be.
"""

import http.client
import json
import time
import urllib.error
import urllib.request
import uuid

from ..api.auth import USER_AGENT, check_chat_url
from . import KevinBusy

HELPER_ENTRY = "calendar-helper"
NO_PARENT = "00000000-0000-0000-0000-000000000000"
MAX_ANSWER_BYTES = 4 * 1024 * 1024
REQUEST_TIMEOUT_SECONDS = 30
SECONDS_BETWEEN_LOOKS = 1

# The server can say "done" a moment before the answer is saved.
LOOKS_WITHOUT_ANSWER = 5
MOST_FAILED_LOOKS = 3


class LibreChatKevin:
    """Sends one prompt at a time and returns the whole answer.

    Two threads can't ask at once. KevinLine lets one in after the other."""

    def __init__(self, chat_url, email, password, open_url, sleep=time.sleep, clock=time.monotonic):
        check_chat_url(chat_url)
        self.chat_url = chat_url.rstrip("/")
        self.email = email
        self.password = password
        self._open_url = open_url
        self._sleep = sleep
        self._clock = clock
        self._token = None
        self._entry = None
        self._give_up_at = 0

    def ask(self, prompt, timeout_seconds):
        """Returns Kevin's answer. Raises KevinBusy when there is none."""
        self._give_up_at = self._clock() + timeout_seconds
        entry = self._find_entry()
        endpoint = str(entry["preset"].get("endpoint") or "")
        started = self._call("POST", f"/api/agents/chat/{endpoint}", _make_question(entry, prompt))
        conversation_id = None
        if isinstance(started, dict):
            conversation_id = started.get("conversationId") or started.get("streamId")
        if not isinstance(conversation_id, str):
            raise KevinBusy("no answer was started")
        return self._wait_for_answer(conversation_id)

    def _find_entry(self):
        """Returns the calendar-helper entry, if it is there and has no tools."""
        if self._entry is not None:
            return self._entry
        config = self._call("GET", "/api/config")
        for entry in _list_entries(config):
            if entry.get("name") == HELPER_ENTRY and not entry.get("mcpServers"):
                self._entry = {**entry, "preset": entry.get("preset") or {}}
                return self._entry
        raise KevinBusy("LibreChat has no calendar-helper entry without tools")

    def _wait_for_answer(self, conversation_id):
        """Looks again and again until the answer is there."""
        quiet_looks = 0
        failed_looks = 0
        while quiet_looks < LOOKS_WITHOUT_ANSWER:
            self._sleep(SECONDS_BETWEEN_LOOKS)
            self._find_seconds_left()
            try:
                is_busy = self._is_still_writing(conversation_id)
            except KevinBusy:
                failed_looks += 1
                if failed_looks == MOST_FAILED_LOOKS:
                    raise
                continue
            failed_looks = 0
            if is_busy:
                quiet_looks = 0
                continue
            answer = _read_answer(self._call("GET", f"/api/messages/{conversation_id}"))
            if answer:
                return answer
            quiet_looks += 1
        raise KevinBusy("there was no answer")

    def _find_seconds_left(self):
        """Returns how long this question can still take. Raises KevinBusy at the end."""
        seconds_left = self._give_up_at - self._clock()
        if seconds_left <= 0:
            raise KevinBusy("the answer took too long")
        return seconds_left

    def _is_still_writing(self, conversation_id):
        """Returns whether Kevin is not done with an answer."""
        path = f"/api/agents/chat/status/{conversation_id}?generationProtocolVersion=2"
        status = self._call("GET", path)
        return isinstance(status, dict) and status.get("active") is True

    def _call(self, method, path, body=None):
        """Makes a call, and signs in first when that is needed."""
        if self._token is None:
            self._sign_in()
        status, answer = self._send(method, path, body)
        if status == 401:
            self._sign_in()
            status, answer = self._send(method, path, body)
        if status >= 400:
            raise KevinBusy(f"LibreChat answered {status}")
        return answer

    def _sign_in(self):
        """Gets a token for the service's own LibreChat user."""
        self._token = None
        login = {"email": self.email, "password": self.password}
        status, answer = self._send("POST", "/api/auth/login", login)
        token = answer.get("token") if isinstance(answer, dict) else None
        if status != 200 or not isinstance(token, str) or answer.get("twoFAPending"):
            raise KevinBusy(f"LibreChat refused the service's own login with {status}")
        self._token = token

    def _send(self, method, path, body=None):
        """Sends one request. Returns the status and the JSON, or None for other text."""
        headers = {"User-Agent": USER_AGENT, "Accept": "application/json"}
        if self._token is not None:
            headers["Authorization"] = f"Bearer {self._token}"
        content = None
        if body is not None:
            content = json.dumps(body).encode()
            headers["Content-Type"] = "application/json"
        request = urllib.request.Request(self.chat_url + path, content, headers, method=method)
        timeout = min(REQUEST_TIMEOUT_SECONDS, self._find_seconds_left())
        try:
            with self._open_url(request, timeout=timeout) as response:
                status, text = response.status, response.read(MAX_ANSWER_BYTES + 1)
        except urllib.error.HTTPError as error:
            with error:
                return error.code, None
        except (OSError, http.client.HTTPException) as error:
            raise KevinBusy("LibreChat can't be reached") from error
        if len(text) > MAX_ANSWER_BYTES:
            raise KevinBusy("LibreChat sent too much")
        try:
            return status, json.loads(text)
        except ValueError:
            return status, None


class ScriptedKevin:
    """Stands in for Kevin in tests. answer is what he says, or a function of the
    prompt."""

    def __init__(self, answer):
        self.answer = answer
        self.prompts = []

    def ask(self, prompt, _timeout_seconds):
        self.prompts.append(prompt)
        if callable(self.answer):
            return self.answer(prompt)
        return self.answer


def _list_entries(config):
    """Returns the entries that LibreChat offers, from its config."""
    if not isinstance(config, dict) or not isinstance(config.get("modelSpecs"), dict):
        return []
    entries = config["modelSpecs"].get("list") or []
    return [entry for entry in entries if isinstance(entry, dict)]


def _make_question(entry, prompt):
    """Returns the body that starts an answer, as LibreChat's own page sends it."""
    preset = entry["preset"]
    body = {
        "text": prompt,
        "sender": "User",
        "isCreatedByUser": True,
        "parentMessageId": NO_PARENT,
        "messageId": str(uuid.uuid4()),
        "error": False,
        "endpoint": preset.get("endpoint"),
        "endpointType": "custom",
        "model": preset.get("model"),
        "modelLabel": preset.get("modelLabel"),
        "spec": entry["name"],
        "maxContextTokens": preset.get("maxContextTokens"),
        "key": "never",
        "isTemporary": True,
        "isRegenerate": False,
        "isContinued": False,
        "ephemeralAgent": {"mcp": []},
        "clientRequestId": str(uuid.uuid4()),
        "generationProtocolVersion": 2,
    }
    return {name: value for name, value in body.items() if value is not None}


def _read_answer(messages):
    """Returns the text of the last message, or "" when Kevin has not written it."""
    if not isinstance(messages, list) or not messages:
        return ""
    message = messages[-1]
    if not isinstance(message, dict) or message.get("isCreatedByUser"):
        return ""
    texts = []
    for part in message.get("content") or []:
        if not isinstance(part, dict):
            continue
        if part.get("type") == "error":
            raise KevinBusy("the model gave up")
        if part.get("type") == "text":
            texts.append(_read_text(part.get("text")))
    return "\n\n".join(filter(None, texts)) or str(message.get("text") or "")


def _read_text(text):
    """Returns the words of a text part, which LibreChat writes in two ways."""
    if isinstance(text, dict):
        text = text.get("value")
    return text if isinstance(text, str) else ""
