"""The two HTTP servers: the API, and /metrics on a port of its own.

Titles, places and addresses never reach a log line or a metric. Those hold
route templates and hidden ids only.
"""

import dataclasses
import json
import threading
import time
import traceback
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from ..feeds.subscriber import Subscriber
from ..google.access import GoogleCodeExchange
from ..google.client import GoogleCalendarClient
from ..invitations.services import InvitationServices
from ..kevin.service import CalendarKevin
from ..logjson import hide_id, log
from ..kevin_tasks import KevinTasks
from ..memory.reporter import PlanReporter
from ..metrics import Registry
from ..store.answers import AnswerStore
from ..store.app_passwords import AppPasswordStore
from ..store.busy_times import BusyTimes
from ..store.calendars import CalendarStore, NotAllowed, NotFound, ReadOnlyCalendar
from ..store.changes import ChangeStore
from ..store.database import Database
from ..store.dav_objects import DavObjectStore
from ..store.dav_writer import DavWriter
from ..store.debug_reports import DebugReportStore
from ..store.events import EventStore
from ..store.exporter import Exporter
from ..store.feed_tokens import FeedTokenStore
from ..store.files import FileStore
from ..store.google_links import GoogleLinkStore
from ..store.guests import NotTheOrganizer
from ..store.importer import Importer
from ..store.series import SeriesStore
from ..store.people import PeopleStore
from ..store.shares import ShareStore
from ..store.subscriptions import SubscriptionStore
from ..store.trash import TrashStore
from . import (
    app_password_calls,
    debug_calls,
    feed_calls,
    file_calls,
    google_calls,
    guest_calls,
    kevin_calls,
    task_calls,
    validate,
)
from .auth import LibreChatAuth, LoginCheckDown, read_basic_login, user_id_for
from .calls import PATHS_WITHOUT_LOGIN, ROUTES
from .connection import is_post_quantum
from .dav_answers import DavAnswer, DavProblem, ask_for_app_password
from .dav_calls import DAV_PATH
from .errors import (
    ApiError,
    bad_request,
    login_check_down,
    not_allowed,
    not_found,
    not_the_organizer,
    read_only,
    sign_in_again,
)
from .file_answer import FileAnswer
from .routing import compile_routes, find_route
from .sync_calls import LIVE_PATH, LiveConnections

MAX_JSON_BYTES = 2 * 1024 * 1024

# The calls whose answers are not kept for an Idempotency-Key.
CALLS_WITHOUT_KEY = (
    # A file is too large to compare, and does nothing when it comes again.
    file_calls.post_import,
    file_calls.post_file,
    # The answer has a secret in it.
    feed_calls.post_feed,
    app_password_calls.post_app_password,
    # Nobody else could write while these wait for another server.
    feed_calls.post_subscription,
    feed_calls.refresh_subscription,
    google_calls.post_google_access,
    google_calls.post_google_calendars,
    google_calls.post_google_import,
    # Nobody else could write while these wait for Kevin Email.
    guest_calls.post_invitations,
    guest_calls.post_answer,
    # This keeps nothing.
    guest_calls.post_busy_times,
    kevin_calls.post_quick_add,
    kevin_calls.post_ask,
    # Nobody else could write while this waits for Kevin's inbox.
    kevin_calls.put_memory,
    debug_calls.post_debug_report,
    # Nobody else could write while these wait for Kevin Tasks. It gets the key.
    task_calls.post_task,
    task_calls.patch_task,
    task_calls.finish_task,
    task_calls.reopen_task,
)

MAX_CONNECTIONS = 200
SLOW_CLIENT_SECONDS = 60
CLIENT_LEFT = 499

# Shorter than the minute after which a proxy gives up on a quiet connection.
KEEPALIVE_SECONDS = 25


@dataclasses.dataclass
class Services:
    """Everything a call can use. main.py makes it."""

    auth: LibreChatAuth
    database: Database
    people: PeopleStore
    calendars: CalendarStore
    shares: ShareStore
    events: EventStore
    series: SeriesStore
    trash: TrashStore
    importer: Importer
    exporter: Exporter
    subscriptions: SubscriptionStore
    subscriber: Subscriber
    files: FileStore
    feed_tokens: FeedTokenStore
    app_passwords: AppPasswordStore
    dav_objects: DavObjectStore
    dav_writer: DavWriter
    google_access: GoogleCodeExchange | None
    google: GoogleCalendarClient
    google_links: GoogleLinkStore
    changes: ChangeStore
    answers: AnswerStore
    kevin: CalendarKevin
    plan_reporter: PlanReporter
    kevin_tasks: KevinTasks | None
    invitations: InvitationServices
    busy_times: BusyTimes
    service_secret: str | None
    video_call_site: str | None
    debug_reports: DebugReportStore
    metrics: Registry
    vpn_networks: list
    live_connections: LiveConnections = dataclasses.field(default_factory=LiveConnections)
    keepalive_seconds: float = KEEPALIVE_SECONDS


class LimitedServer(ThreadingHTTPServer):
    """A thread per connection, but only so many, so a flood can't use up the
    memory."""

    daemon_threads = True
    request_queue_size = 64

    def __init__(self, address, handler_class):
        self._free_connections = threading.BoundedSemaphore(MAX_CONNECTIONS)
        super().__init__(address, handler_class)

    def process_request(self, request, client_address):
        if not self._free_connections.acquire(blocking=False):
            self.shutdown_request(request)
            return
        try:
            super().process_request(request, client_address)
        except Exception:
            self._free_connections.release()
            raise

    def process_request_thread(self, request, client_address):
        try:
            super().process_request_thread(request, client_address)
        finally:
            self._free_connections.release()


class ApiRequest(BaseHTTPRequestHandler):
    """One request to the API. The call functions get this object."""

    server_version = "kevincal"
    sys_version = ""
    timeout = SLOW_CLIENT_SECONDS
    routes = compile_routes(ROUTES)

    @property
    def services(self):
        """What the calls work with."""
        return self.server.services

    def log_message(self, *_args):
        """Replaced by one JSON line per request, in _record()."""

    def do_GET(self):
        self._answer()

    def do_POST(self):
        self._answer()

    def do_PUT(self):
        self._answer()

    def do_PATCH(self):
        self._answer()

    def do_DELETE(self):
        self._answer()

    def do_OPTIONS(self):
        self._answer()

    def do_PROPFIND(self):
        self._answer()

    def do_PROPPATCH(self):
        self._answer()

    def do_REPORT(self):
        self._answer()

    def _answer(self):
        """Answers the request, whatever goes wrong, and records it."""
        started_at = time.monotonic()
        url = urllib.parse.urlsplit(self.path)
        self.query = urllib.parse.parse_qs(url.query, keep_blank_values=True)
        self.person = None
        self.token = None
        self.saved_body = None
        self.status = 500
        route, self.path_values, allowed_methods = find_route(self.routes, self.command, url.path)
        self.route_template = route.template if route else None
        try:
            self._call(route, allowed_methods)
        except (BrokenPipeError, ConnectionResetError):
            self.status = CLIENT_LEFT
        self._record(route.template if route else "unmatched", time.monotonic() - started_at)

    def _call(self, route, allowed_methods):
        """Runs the call and sends its answer or its error."""
        try:
            if route is None:
                raise _no_such_call(allowed_methods)
            if route.template.startswith(DAV_PATH):
                self._sign_in_other_app()
            elif route.template not in PATHS_WITHOUT_LOGIN:
                self._sign_in()
            if route.template == LIVE_PATH:
                route.answer(self)
                return
            status, body = self._answer_once(route)
        except ApiError as error:
            self.send_error_json(error)
        except DavProblem as problem:
            self._send_answer(problem.status, problem.answer())
        except NotFound:
            self.send_error_json(not_found())
        except NotTheOrganizer:
            self.send_error_json(not_the_organizer())
        except ReadOnlyCalendar:
            self.send_error_json(read_only())
        except NotAllowed:
            self.send_error_json(not_allowed())
        except (BrokenPipeError, ConnectionResetError):
            raise
        except Exception as error:  # Any bug must still get an answer.
            _log_crash(route, error)
            self.send_error_json(ApiError(500, "Something went wrong on the home server."))
        else:
            self._send_answer(status, body)

    def _answer_once(self, route):
        """Runs the call, or repeats the answer to a write that came before."""
        key = validate.idempotency_key(self.headers.get("Idempotency-Key"))
        if key is None or self.command == "GET" or route.answer in CALLS_WITHOUT_KEY:
            return route.answer(self)
        if self.headers.get("Content-Length"):
            # A slow client must not hold the store's lock.
            self.saved_body = self.read_body(MAX_JSON_BYTES)
        answers = self.services.answers
        call = answers.name_call(self.command, self.path, self.saved_body or b"")
        # One transaction, so a crash can't keep the change and lose its answer.
        with self.services.database.transaction():
            old_answer = answers.find(self.person.id, key, call)
            if old_answer is not None:
                return old_answer
            status, body = route.answer(self)
            answers.save(self.person.id, key, call, status, body)
        return status, body

    def _sign_in(self):
        """Finds out who is calling. Stops the call if it is nobody we know."""
        scheme, _space, token = self.headers.get("Authorization", "").partition(" ")
        if scheme != "Bearer":
            raise sign_in_again()
        try:
            self.token = token.strip()
            person = self.services.auth.person_for(self.token)
        except LoginCheckDown:
            raise login_check_down() from None
        if person is None:
            raise sign_in_again()
        if not self.services.people.knows(person):
            with self.services.database.transaction():
                if self.services.people.remember(person):
                    self.services.shares.welcome(person.id)
        self.person = person
        self._count_post_quantum()

    def _sign_in_other_app(self):
        """Finds out whose app password another calendar app has."""
        address, password = read_basic_login(self.headers.get("Authorization", ""))
        user_id = self.services.app_passwords.find_user_id(password) if password else None
        # Someone who was taken off the list of owners must lose their other apps too.
        if user_id is None or user_id != user_id_for(address) or not self.services.auth.is_owner(user_id):
            raise ask_for_app_password()
        self.person = self.services.people.find(user_id)
        self._count_post_quantum()

    def _count_post_quantum(self):
        """Counts whether the client's connection was post-quantum."""
        tls_group = self.headers.get("X-SSL-Curve")
        post_quantum = "unknown"
        if tls_group:
            post_quantum = str(is_post_quantum(tls_group)).lower()
        self.services.metrics.increase("kevincal_client_pq_total", post_quantum=post_quantum)

    def _record(self, template, seconds):
        """Counts the request and writes its log line."""
        self.services.metrics.increase(
            "kevincal_http_requests_total", route=template, code=self.status)
        # A live connection lasts as long as the app is open.
        if template != LIVE_PATH:
            self.services.metrics.observe("kevincal_http_request_seconds", seconds, route=template)
        hidden_user_id = hide_id(self.person.id) if self.person else None
        log("http", method=self.command, route=template, code=self.status,
            ms=int(seconds * 1000), user=hidden_user_id)

    def read_body(self, max_bytes):
        """Returns the request's body, unless it is too large."""
        if self.saved_body is not None:
            return self.saved_body
        length_header = self.headers.get("Content-Length", "")
        if not length_header.isdecimal():
            self.close_connection = True
            raise ApiError(411, "send Content-Length")
        length = int(length_header)
        if length > max_bytes:
            self.close_connection = True
            raise ApiError(413, "too large")
        return self.rfile.read(length)

    def read_json(self, max_bytes=MAX_JSON_BYTES):
        """Returns the request's JSON body."""
        content_type = self.headers.get_content_type()
        if content_type != "application/json":
            raise bad_request("send Content-Type: application/json")
        try:
            return json.loads(self.read_body(max_bytes))
        except ValueError:
            raise bad_request("the body is not valid JSON") from None

    def _send_answer(self, status, body):
        """Sends what a call function returned."""
        if isinstance(body, FileAnswer):
            headers = {"Content-Disposition": body.disposition()}
            self._send(status, body.content, body.content_type, headers)
        elif isinstance(body, DavAnswer):
            self._send(status, body.content, body.content_type, body.headers)
        else:
            self.send_json(status, body)

    def send_json(self, status, body, headers=None):
        """Sends a JSON answer."""
        self._send(status, json.dumps(body).encode(), "application/json", headers)

    def _send(self, status, content, content_type, headers=None):
        """Sends a whole answer."""
        self.status = status
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(content)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        for name, value in (headers or {}).items():
            self.send_header(name, value)
        self.end_headers()
        self.wfile.write(content)

    def start_event_stream(self):
        """Sends the headers of an answer that stays open."""
        self.status = 200
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        # nginx would keep the events until it has a full buffer of them.
        self.send_header("X-Accel-Buffering", "no")
        self.end_headers()

    def send_error_json(self, error):
        """Sends an ApiError as the Error of the API."""
        body = {"error": error.message, **error.more_fields}
        if error.code:
            body["code"] = error.code
        self.send_json(error.status, body, error.headers)


def _no_such_call(allowed_methods):
    """Returns the error for a path or method the API does not have."""
    if allowed_methods:
        return ApiError(405, "method not allowed", headers={"Allow": ", ".join(allowed_methods)})
    return not_found()


def _log_crash(route, error):
    """Logs where an unexpected error came from. Its message may hold a
    person's words, so only its type is logged."""
    last_frame = traceback.extract_tb(error.__traceback__)[-1]
    file_name = last_frame.filename.rsplit("/", 1)[-1]
    log("call_crashed", route=route.template if route else None,
        error=type(error).__name__, at=f"{file_name}:{last_frame.lineno}")


class MetricsRequest(BaseHTTPRequestHandler):
    """Answers GET /metrics. It has no login, so its port is never published."""

    server_version = "kevincal"
    sys_version = ""
    timeout = SLOW_CLIENT_SECONDS

    def log_message(self, *_args):
        """Scrapes are not logged."""

    def do_GET(self):
        if self.path != "/metrics":
            self.send_error(404)
            return
        services = self.server.services
        services.metrics.set("kevincal_store_bytes", services.database.size_in_bytes())
        text = services.metrics.text().encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; version=0.0.4; charset=utf-8")
        self.send_header("Content-Length", str(len(text)))
        self.end_headers()
        self.wfile.write(text)


def make_api_server(services, host, port):
    """Makes the API's server. Port 0 picks a free one."""
    # An alert watches these, and it needs a first sample at zero.
    for post_quantum in ("true", "false", "unknown"):
        services.metrics.increase("kevincal_client_pq_total", 0, post_quantum=post_quantum)
    server = LimitedServer((host, port), ApiRequest)
    server.services = services
    return server


def make_metrics_server(services, host, port):
    """Makes the server for /metrics. Port 0 picks a free one."""
    server = LimitedServer((host, port), MetricsRequest)
    server.services = services
    return server
