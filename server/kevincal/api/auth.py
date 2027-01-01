"""Who is calling, asked of LibreChat.

The app sends the login it uses for Kevin's chat. This service asks LibreChat
GET /api/user whose login it is. The token is never stored or logged: the
cache is keyed by its SHA-256.

Only the whole addresses in KEVINCAL_OWNERS get in. An empty list lets nobody
in.
"""

import base64
import hashlib
import json
import ssl
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

from ..logjson import log
from ..models import Person

ACCEPTED_SECONDS = 60
REFUSED_SECONDS = 10
MAX_CACHED_LOGINS = 500
MAX_TOKEN_LENGTH = 4096
REQUEST_TIMEOUT_SECONDS = 10

# LibreChat's limiter refuses some clients that don't look like a browser.
USER_AGENT = (
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) "
    "Chrome/130.0.0.0 Safari/537.36")


class LoginCheckDown(Exception):
    """LibreChat could not say whose login this is. That is not a refusal."""


class RefuseRedirects(urllib.request.HTTPRedirectHandler):
    """Stops a redirect from carrying the person's token to another host."""

    def redirect_request(self, *_args, **_kwargs):
        return None


def parse_owners(text):
    """Reads KEVINCAL_OWNERS, a comma-separated list of email addresses."""
    owners = set()
    for entry in text.split(","):
        address = entry.strip().lower()
        if not address:
            continue
        if "@" not in address:
            raise ValueError("KEVINCAL_OWNERS lists whole email addresses")
        owners.add(address)
    return frozenset(owners)


def user_id_for(address):
    """Returns a person's id. Kevin Email uses the same one."""
    return "u_" + address.strip().lower()


def read_basic_login(header):
    """Returns the (address, password) of an Authorization header that another
    calendar app sends. Both are empty when it has none."""
    scheme, _space, encoded_login = header.partition(" ")
    if scheme.lower() != "basic":
        return "", ""
    try:
        login = base64.b64decode(encoded_login, validate=True).decode()
    except ValueError:
        return "", ""
    address, _colon, password = login.partition(":")
    return address, password


def check_chat_url(chat_url):
    """Checks the address of LibreChat."""
    check_service_url(chat_url, "KEVINCAL_CHAT_URL")


def check_service_url(url, setting):
    """Allows https, or http to a Service that never leaves the cluster."""
    parts = urllib.parse.urlsplit(url)
    host = parts.hostname or ""
    if parts.scheme == "https" and host:
        return
    if parts.scheme == "http" and host.endswith((".svc", ".svc.cluster.local")):
        return
    raise ValueError(
        f"{setting} must be https://, or http:// to a *.svc.cluster.local Service")


def open_without_redirects(ca_file=None):
    """Makes the function that calls LibreChat over TLS 1.3."""
    context = ssl.create_default_context(cafile=ca_file)
    context.minimum_version = ssl.TLSVersion.TLSv1_3
    opener = urllib.request.build_opener(
        urllib.request.HTTPSHandler(context=context), RefuseRedirects)
    return opener.open


class LibreChatAuth:
    """Turns a chat token into a Person."""

    def __init__(self, chat_url, owners, open_url, clock=time.monotonic):
        check_chat_url(chat_url)
        self.user_url = chat_url.rstrip("/") + "/api/user"
        self.owners = owners
        self._open_url = open_url
        self._clock = clock
        self._lock = threading.Lock()
        # Token hash to (person or None, when it was checked).
        self._checked_logins = {}

    def is_owner(self, user_id):
        """True while this person is still listed in KEVINCAL_OWNERS."""
        return user_id.removeprefix("u_") in self.owners

    def person_for(self, token):
        """Returns whose login this is, or None. Raises LoginCheckDown."""
        if not token or len(token) > MAX_TOKEN_LENGTH:
            return None
        token_hash = hashlib.sha256(token.encode()).hexdigest()
        now = self._clock()
        with self._lock:
            checked_login = self._checked_logins.get(token_hash)
        if checked_login is not None:
            person, checked_at = checked_login
            seconds_to_keep = ACCEPTED_SECONDS if person else REFUSED_SECONDS
            if now - checked_at < seconds_to_keep:
                return person
        person = self._ask_librechat(token)
        with self._lock:
            if len(self._checked_logins) >= MAX_CACHED_LOGINS:
                self._make_room()
            self._checked_logins[token_hash] = (person, now)
        return person

    def _make_room(self):
        """Drops refused logins first, so a flood of made-up tokens does not
        push out the people who are signed in."""
        accepted_logins = {}
        for token_hash, (person, checked_at) in self._checked_logins.items():
            if person is not None:
                accepted_logins[token_hash] = (person, checked_at)
        if len(accepted_logins) >= MAX_CACHED_LOGINS:
            accepted_logins = {}
        self._checked_logins = accepted_logins

    def _ask_librechat(self, token):
        """Asks LibreChat whose token this is."""
        request = urllib.request.Request(self.user_url, headers={
            "Authorization": "Bearer " + token,
            "User-Agent": USER_AGENT,
            "Accept": "application/json",
        })
        try:
            with self._open_url(request, timeout=REQUEST_TIMEOUT_SECONDS) as response:
                user = json.load(response)
        except urllib.error.HTTPError as error:
            log("login_check_failed", status=error.code)
            if error.code in (401, 403):
                return None
            raise LoginCheckDown() from None
        except (OSError, ValueError) as error:
            log("login_check_failed", error=type(error).__name__)
            raise LoginCheckDown() from None
        if not isinstance(user, dict):
            raise LoginCheckDown()
        return self._listed_person(user)

    def _listed_person(self, user):
        """Returns the Person for LibreChat's answer if they are an owner."""
        address = str(user.get("email") or "").strip().lower()
        if address not in self.owners:
            log("login_not_listed")
            return None
        name = str(user.get("name") or user.get("username") or address)
        return Person(user_id_for(address), name[:100])
