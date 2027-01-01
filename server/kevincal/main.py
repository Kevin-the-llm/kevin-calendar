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
from .kevin.choose import EventChooser
from .kevin.client import LibreChatKevin
from .kevin.service import CalendarKevin
from .kevin_tasks import KevinTasks
from .logjson import log
from .mail.finder import EmailReminderFinder
from .mail.mailbox import Mailbox
from .mail.reminder_mailer import ReminderMailer
from .memory.inbox import Inbox
from .memory.plans import PlanFinder
from .memory.reporter import PlanReporter
from .metrics import Registry
from .store.answers import AnswerStore
from .store.calendars import CalendarStore
from .store.changes import ChangeStore
from .store.crypto import Keyring
from .store.database import Database
from .store.debug_reports import DebugReportStore
from .store.events import EventStore
from .store.exporter import Exporter
from .store.feed_tokens import FeedTokenStore
from .store.google_links import GoogleLinkStore
from .store.importer import Importer
from .store.people import PeopleStore
from .store.reported_plans import ReportedPlanStore
from .store.sent_reminders import SentReminderStore
from .store.series import SeriesStore
from .store.shares import ShareStore
from .store.subscriptions import SubscriptionStore
from .times import known_time_zones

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


def make_mailbox(environment):
    """Makes what sends emails, or returns None without an account to send from."""
    host = environment.get("KEVINCAL_SMTP_HOST")
    user = environment.get("KEVINCAL_SMTP_USER")
    password = environment.get("KEVINCAL_SMTP_PASSWORD")
    if not host or not user or not password:
        return None
    return Mailbox(
        host, int(environment.get("KEVINCAL_SMTP_PORT") or 587), user, password,
        environment.get("KEVINCAL_SMTP_FROM") or user,
        make_tls_context(environment.get("KEVINCAL_CA_FILE") or None))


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
        importer=importer,
        exporter=Exporter(database, calendars, events),
        subscriptions=subscriptions,
        subscriber=Subscriber(calendars, subscriptions, importer, make_fetcher(environment), metrics),
        feed_tokens=FeedTokenStore(database, changes, calendars),
        google_access=make_google_access(environment),
        google=GoogleCalendarClient(open_without_redirects()),
        google_links=GoogleLinkStore(database, calendars),
        changes=changes,
        answers=AnswerStore(database),
        kevin=CalendarKevin(make_asker(environment), EventChooser(calendars, events), metrics),
        plan_reporter=PlanReporter(
            make_inbox(environment), auth, people, changes, plans, ReportedPlanStore(database)),
        reminder_mailer=ReminderMailer(
            make_mailbox(environment), auth, people, changes,
            EmailReminderFinder(calendars, events), SentReminderStore(database)),
        kevin_tasks=make_kevin_tasks(environment),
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

    housekeeping = Housekeeping(services.events, services.changes, services.answers)
    housekeeping.start()
    services.subscriber.start()
    services.plan_reporter.start()
    services.reminder_mailer.start()

    def stop(_signal_number, _frame):
        # shutdown() waits for serve_forever(), which runs on this thread.
        threading.Thread(target=api_server.shutdown, daemon=True).start()

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    log("started", port=api_server.server_port)
    api_server.serve_forever()
    metrics_server.shutdown()
    services.reminder_mailer.stop()
    services.plan_reporter.stop()
    services.subscriber.stop()
    housekeeping.stop()
    services.database.close()
    log("stopped")


if __name__ == "__main__":
    main()
