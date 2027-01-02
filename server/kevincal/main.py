"""Starts the service. The README lists its settings."""

import os
import signal
import threading
from pathlib import Path

from .api.auth import LibreChatAuth, open_without_redirects, parse_owners
from .api.connection import DEFAULT_VPN_NETWORKS, parse_networks
from .api.server import Services, make_api_server, make_metrics_server
from .feeds.fetcher import FeedFetcher, make_tls_context, parse_allowed_hosts
from .feeds.subscriber import Subscriber
from .google.access import GoogleCodeExchange
from .google.client import GoogleCalendarClient
from .housekeeping import Housekeeping
from .invitations.services import make_invitation_services
from .kevin.choose import EventChooser
from .kevin.client import LibreChatKevin
from .kevin.service import CalendarKevin
from .kevin_mail import KevinMail
from .kevin_tasks import KevinTasks
from .logjson import log
from .memory.inbox import Inbox
from .memory.plans import PlanFinder
from .memory.reporter import PlanReporter
from .metrics import Registry
from .store.answers import AnswerStore
from .store.app_passwords import AppPasswordStore
from .store.busy_times import BusyTimes
from .store.calendars import CalendarStore
from .store.changes import ChangeStore
from .store.crypto import Keyring
from .store.database import Database
from .store.dav_objects import DavObjectStore
from .store.dav_writer import DavWriter
from .store.debug_reports import DebugReportStore
from .store.events import EventStore
from .store.exporter import Exporter
from .store.feed_tokens import FeedTokenStore
from .store.files import FileStore
from .store.google_links import GoogleLinkStore
from .store.importer import Importer
from .store.people import PeopleStore
from .store.reported_plans import ReportedPlanStore
from .store.series import SeriesStore
from .store.shares import ShareStore
from .store.subscriptions import SubscriptionStore
from .store.trash import TrashStore
from .times import known_time_zones
from .video import read_call_site

DEFAULT_DATABASE = "/data/kevincal.db"


def read_time_zone(environment):
    """Returns the zone for people who never picked one."""
    time_zone = environment.get("KEVINCAL_TZ") or environment.get("TZ") or "UTC"
    if time_zone not in known_time_zones():
        raise SystemExit("KEVINCAL_TZ is not a known time zone.")
    return time_zone


def make_auth(environment):
    """Makes the login check against LibreChat."""
    chat_url = environment.get("KEVINCAL_CHAT_URL")
    if not chat_url:
        raise SystemExit("KEVINCAL_CHAT_URL is required.")
    owners = parse_owners(environment.get("KEVINCAL_OWNERS", ""))
    ca_file = environment.get("KEVINCAL_CA_FILE") or None
    return LibreChatAuth(chat_url, owners, open_without_redirects(ca_file))


def make_fetcher(environment):
    """Makes what reads the addresses of subscriptions."""
    return FeedFetcher(
        make_tls_context(environment.get("KEVINCAL_CA_FILE") or None),
        parse_allowed_hosts(environment.get("KEVINCAL_HOST_ALLOWLIST", "")))


def make_asker(environment):
    """Makes what talks to Kevin, or returns None without a login for him."""
    email = environment.get("KEVINCAL_LIBRECHAT_EMAIL")
    password = environment.get("KEVINCAL_LIBRECHAT_PASSWORD")
    if not email or not password:
        return None
    ca_file = environment.get("KEVINCAL_CA_FILE") or None
    return LibreChatKevin(
        environment["KEVINCAL_CHAT_URL"], email, password, open_without_redirects(ca_file))


def make_inbox(environment):
    """Makes what talks to Kevin's inbox, or returns None without one."""
    url = environment.get("KEVINCAL_INBOX_URL")
    secret = environment.get("KEVINCAL_INBOX_SECRET")
    if not url or not secret:
        return None
    ca_file = environment.get("KEVINCAL_CA_FILE") or None
    return Inbox(url, secret, open_without_redirects(ca_file))


def make_kevin_tasks(environment):
    """Makes what asks Kevin Tasks, or returns None without it."""
    url = environment.get("KEVINCAL_TASKS_URL")
    secret = environment.get("KEVINCAL_TASKS_SECRET")
    if not url or not secret:
        return None
    website = environment.get("KEVINCAL_TASKS_WEBSITE") or None
    if website is not None and not website.startswith("https://"):
        raise SystemExit("KEVINCAL_TASKS_WEBSITE must be https://.")
    ca_file = environment.get("KEVINCAL_CA_FILE") or None
    return KevinTasks(url, secret, website, open_without_redirects(ca_file))


def make_kevin_mail(environment):
    """Makes what sends invitations, or returns None without Kevin Email."""
    url = environment.get("KEVINCAL_MAIL_URL")
    if not url:
        return None
    ca_file = environment.get("KEVINCAL_CA_FILE") or None
    return KevinMail(url, open_without_redirects(ca_file))


def find_debug_folder(environment):
    """Returns where debug reports go: next to the store, if nothing else is set."""
    store_folder = Path(environment.get("KEVINCAL_DB", DEFAULT_DATABASE)).parent
    return environment.get("KEVINCAL_DEBUG_DIR") or store_folder / "debug-reports"


def make_google_access(environment):
    """Makes this server's client at Google. Without it, nobody can import from there."""
    client_id = environment.get("KEVINCAL_GOOGLE_CLIENT_ID")
    client_secret = environment.get("KEVINCAL_GOOGLE_CLIENT_SECRET")
    if not client_id or not client_secret:
        return None
    return GoogleCodeExchange(client_id, client_secret, open_without_redirects())


def make_services(environment):
    """Makes everything the calls use, from the environment's settings."""
    auth = make_auth(environment)
    time_zone = read_time_zone(environment)
    keyring = Keyring.from_environment(environment)
    database = Database(environment.get("KEVINCAL_DB", DEFAULT_DATABASE), keyring)
    changes = ChangeStore(database)
    calendars = CalendarStore(database, changes)
    events = EventStore(database, changes, calendars)
    importer = Importer(database, calendars, events)
    exporter = Exporter(database, calendars, events)
    dav_objects = DavObjectStore(database, calendars, events, changes, exporter)
    subscriptions = SubscriptionStore(database, changes)
    people = PeopleStore(database, changes, time_zone)
    plans = PlanFinder(database, calendars, events, subscriptions)
    metrics = Registry()
    return Services(
        auth=auth,
        database=database,
        people=people,
        calendars=calendars,
        shares=ShareStore(database, changes, calendars),
        events=events,
        series=SeriesStore(database, events),
        trash=TrashStore(database, events),
        importer=importer,
        exporter=exporter,
        subscriptions=subscriptions,
        subscriber=Subscriber(calendars, subscriptions, importer, make_fetcher(environment), metrics),
        files=FileStore(database, calendars, events),
        feed_tokens=FeedTokenStore(database, changes, calendars),
        app_passwords=AppPasswordStore(database),
        dav_objects=dav_objects,
        dav_writer=DavWriter(database, calendars, events, importer, dav_objects),
        google_access=make_google_access(environment),
        video_call_site=read_call_site(environment.get("KEVINCAL_VIDEO_CALL_SITE")),
        google=GoogleCalendarClient(open_without_redirects()),
        google_links=GoogleLinkStore(database, calendars),
        changes=changes,
        answers=AnswerStore(database),
        kevin=CalendarKevin(make_asker(environment), EventChooser(calendars, events), metrics),
        plan_reporter=PlanReporter(
            make_inbox(environment), auth, people, changes, plans, ReportedPlanStore(database)),
        kevin_tasks=make_kevin_tasks(environment),
        invitations=make_invitation_services(
            auth, database, calendars, events, importer, exporter, people, make_kevin_mail(environment)),
        busy_times=BusyTimes(calendars, events, people),
        service_secret=environment.get("KEVINCAL_SERVICE_SECRET") or None,
        debug_reports=DebugReportStore(find_debug_folder(environment)),
        metrics=metrics,
        vpn_networks=parse_networks(environment.get("KEVINCAL_VPN_NETS", DEFAULT_VPN_NETWORKS)))


def main():
    """Serves until the process is told to stop."""
    services = make_services(os.environ)
    host = os.environ.get("KEVINCAL_HOST", "0.0.0.0")
    api_server = make_api_server(services, host, int(os.environ.get("KEVINCAL_PORT", "8080")))
    metrics_server = make_metrics_server(
        services, host, int(os.environ.get("KEVINCAL_METRICS_PORT", "9100")))
    threading.Thread(target=metrics_server.serve_forever, daemon=True).start()

    housekeeping = Housekeeping(
        services.events, services.trash, services.files, services.changes, services.answers,
        services.dav_objects)
    housekeeping.start()
    services.subscriber.start()
    services.plan_reporter.start()

    def stop(_signal_number, _frame):
        # shutdown() waits for serve_forever(), which runs on this thread.
        threading.Thread(target=api_server.shutdown, daemon=True).start()

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    log("started", port=api_server.server_port)
    api_server.serve_forever()
    metrics_server.shutdown()
    services.plan_reporter.stop()
    services.subscriber.stop()
    housekeeping.stop()
    services.database.close()
    log("stopped")


if __name__ == "__main__":
    main()
