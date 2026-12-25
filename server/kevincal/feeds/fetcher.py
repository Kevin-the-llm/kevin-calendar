"""Reads a calendar file from an address that a person typed.

The address must not be a way into the home network. So the service only calls
public addresses, over https. It looks a name up once, checks what it found, also
after each redirect, and connects to exactly that. A second lookup could give an
address at home (DNS rebinding).
"""

import contextlib
import dataclasses
import http.client
import ipaddress
import socket
import ssl
import threading
import time
import urllib.parse

MOST_BYTES = 10 * 1024 * 1024
MOST_SECONDS = 20
MOST_REDIRECTS = 5
REDIRECT_STATUSES = (301, 302, 303, 307, 308)
HTTPS_PORT = 443

# Calendar apps write https addresses like this, so that a tap opens them.
CALENDAR_APP_SCHEMES = ("webcal", "webcals")

# Says nothing about the person or the app's version.
USER_AGENT = "Mozilla/5.0 (compatible; CalendarReader)"

INTERNAL_ENDINGS = (
    ".local", ".internal", ".home", ".lan", ".svc", ".cluster.local", ".localhost", ".arpa")

# These IPv6 networks stand for an IPv4 address that could be one at home.
NETWORKS_AROUND_OTHERS = (
    ipaddress.ip_network("64:ff9b::/96"),
    ipaddress.ip_network("2002::/16"),
    ipaddress.ip_network("fec0::/10"),
)

# What a person reads about a feed that doesn't work.
PROBLEMS = {
    "bad_address": "The address must start with https:// or webcal://.",
    "private_address": "This address is not on the public internet, so the home server doesn't read it.",
    "unknown_host": "There is no server with this name.",
    "unreachable": "The server can't be reached.",
    "too_slow": "The server took too long to answer.",
    "login_needed": "The server doesn't let us read it. Use the calendar's public or secret address.",
    "nothing_there": "There is nothing at this address.",
    "server_error": "The server has a problem of its own.",
    "too_many_redirects": "The address leads from one place to the next without an end.",
    "too_large": "This calendar is larger than 10 MB.",
    "not_a_calendar": "There is no calendar file at this address.",
}


class FeedProblem(Exception):
    """A feed can't be read. The kind is one of PROBLEMS."""

    def __init__(self, kind):
        super().__init__(kind)
        self.kind = kind


@dataclasses.dataclass(frozen=True)
class FetchedFile:
    """What was at an address. The etag names this version of it."""

    content: bytes
    etag: str | None


@dataclasses.dataclass(frozen=True)
class _Target:
    """An address, taken apart."""

    host: str
    port: int
    path: str


def parse_allowed_hosts(text):
    """Reads KEVINCAL_HOST_ALLOWLIST, a comma-separated list of host names."""
    hosts = set()
    for entry in text.split(","):
        if entry.strip():
            hosts.add(entry.strip().lower())
    return frozenset(hosts)


def make_tls_context(ca_file=None):
    """Returns what checks certificates. ca_file adds the household's own CA."""
    context = ssl.create_default_context()
    if ca_file:
        context.load_verify_locations(ca_file)
    return context


def host_of(url):
    """Returns the host in an address. Raises FeedProblem."""
    return _read_address(url).host


class FeedFetcher:
    """Reads files over https.

    allowed_hosts may have an address at home, and any port."""

    def __init__(self, tls_context, allowed_hosts=frozenset(), look_up=socket.getaddrinfo):
        self.tls_context = tls_context
        self.allowed_hosts = allowed_hosts
        self.look_up = look_up

    def fetch(self, url, etag=None):
        """Returns the FetchedFile, or None when it is still the version etag.

        Raises FeedProblem."""
        deadline = time.monotonic() + MOST_SECONDS
        url = _with_https(url)
        for _ in range(MOST_REDIRECTS + 1):
            target = _read_address(url)
            connection = _PinnedConnection(target, self._find_address(target), self.tls_context, deadline)
            with _closed_at(connection, deadline), _ask(connection, target, etag) as response:
                if response.status not in REDIRECT_STATUSES:
                    return _read_answer(response, deadline)
                url = urllib.parse.urljoin(url, response.getheader("Location", ""))
        raise FeedProblem("too_many_redirects")

    def _find_address(self, target):
        """Returns the one IP address to connect to.

        Every address of the name must be public, not only the first."""
        is_allowed = target.host in self.allowed_hosts
        if not is_allowed and (target.port != HTTPS_PORT or _is_internal_name(target.host)):
            raise FeedProblem("private_address")
        try:
            found = self.look_up(target.host, target.port, proto=socket.IPPROTO_TCP)
        except (OSError, UnicodeError):
            raise FeedProblem("unknown_host") from None
        addresses = [socket_address[0] for *_kind, socket_address in found]
        if not addresses:
            raise FeedProblem("unknown_host")
        for address in addresses:
            if not is_allowed and not is_public(address):
                raise FeedProblem("private_address")
        return addresses[0]


def _with_https(url):
    """Returns a webcal address as the https address it stands for.

    urljoin() can't follow a redirect like "/new.ics" from a webcal address."""
    scheme, separator, rest = url.strip().partition("://")
    if separator and scheme.lower() in CALENDAR_APP_SCHEMES:
        return f"https://{rest}"
    return url


def _read_address(url):
    """Returns the _Target of an address. Raises FeedProblem."""
    try:
        parts = urllib.parse.urlsplit(url.strip())
        port = parts.port or HTTPS_PORT
    except ValueError:
        raise FeedProblem("bad_address") from None
    if parts.scheme.lower() not in ("https", *CALENDAR_APP_SCHEMES):
        raise FeedProblem("bad_address")
    if not parts.hostname or parts.username or parts.password:
        raise FeedProblem("bad_address")
    path = parts.path or "/"
    if parts.query:
        path = f"{path}?{parts.query}"
    # People paste addresses with letters that HTTP can't send as they are.
    path = urllib.parse.quote(path, safe="/?&=%:@!$'()*+,;~-._")
    return _Target(parts.hostname.rstrip(".").lower(), port, path)


def _is_internal_name(host):
    """Returns whether a name can only be one at home."""
    if ":" in host:
        return False
    return "." not in host or host.endswith(INTERNAL_ENDINGS)


def is_public(address):
    """Returns whether an IP address is on the public internet."""
    ip = ipaddress.ip_address(address.partition("%")[0])
    if ip.version == 6:
        if ip.ipv4_mapped:
            ip = ip.ipv4_mapped
        elif any(ip in network for network in NETWORKS_AROUND_OTHERS):
            return False
    return ip.is_global and not ip.is_multicast and not ip.is_reserved


class _PinnedConnection(http.client.HTTPSConnection):
    """Connects to an address that was checked before. The certificate must still
    be the one of the name."""

    def __init__(self, target, address, tls_context, deadline):
        super().__init__(target.host, target.port, timeout=MOST_SECONDS / 2, context=tls_context)
        self.address = address
        self.deadline = deadline
        self.tls_context = tls_context
        # The library lets go of self.sock while the answer is still being read.
        self.open_socket = None

    def connect(self):
        """Replaces the lookup that the library does here."""
        plain_socket = socket.create_connection((self.address, self.port), self.timeout)
        try:
            self.sock = self.tls_context.wrap_socket(plain_socket, server_hostname=self.host)
        except BaseException:
            plain_socket.close()
            raise
        self.open_socket = self.sock
        # interrupt() had nothing to close if it came before this.
        if time.monotonic() >= self.deadline:
            raise TimeoutError()

    def interrupt(self):
        """Ends a read that another thread is waiting in."""
        if self.open_socket is not None:
            with contextlib.suppress(OSError):
                # SSLSocket's own shutdown() is not made for two threads.
                socket.socket.shutdown(self.open_socket, socket.SHUT_RDWR)


@contextlib.contextmanager
def _closed_at(connection, deadline):
    """Closes the connection at the end, or at the deadline.

    A timeout alone is not enough: a server can send one byte at a time."""
    timer = threading.Timer(max(deadline - time.monotonic(), 0), connection.interrupt)
    timer.daemon = True
    timer.start()
    try:
        yield
    except (OSError, ValueError, http.client.HTTPException) as error:
        if isinstance(error, TimeoutError) or time.monotonic() >= deadline:
            raise FeedProblem("too_slow") from None
        raise FeedProblem("unreachable") from None
    finally:
        timer.cancel()
        connection.close()


def _ask(connection, target, etag):
    """Sends the request, with nothing about the person in it."""
    headers = {"User-Agent": USER_AGENT, "Accept": "text/calendar, */*;q=0.5", "Accept-Encoding": "identity"}
    if etag:
        headers["If-None-Match"] = etag
    connection.request("GET", target.path, headers=headers)
    return connection.getresponse()


def _read_answer(response, deadline):
    """Returns the FetchedFile in an answer, or None for "not modified"."""
    if response.status == 304:
        return None
    if response.status in (401, 403):
        raise FeedProblem("login_needed")
    if response.status in (404, 410):
        raise FeedProblem("nothing_there")
    if response.status != 200:
        raise FeedProblem("server_error")
    content = response.read(MOST_BYTES + 1)
    if len(content) > MOST_BYTES:
        raise FeedProblem("too_large")
    # A read that was interrupted can look like the end of the file.
    if time.monotonic() >= deadline:
        raise FeedProblem("too_slow")
    return FetchedFile(content, response.getheader("ETag"))
