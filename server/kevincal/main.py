"""Starts the service. The README lists its settings."""

import os
import signal
import threading

from .api.auth import LibreChatAuth, open_without_redirects, parse_owners
from .api.connection import DEFAULT_VPN_NETWORKS, parse_networks
from .api.server import Services, make_api_server, make_metrics_server
from .housekeeping import Housekeeping
from .logjson import log
from .metrics import Registry
from .store.answers import AnswerStore
from .store.calendars import CalendarStore
from .store.changes import ChangeStore
from .store.crypto import Keyring
from .store.database import Database
from .store.events import EventStore
from .store.exporter import Exporter
from .store.importer import Importer
from .store.people import PeopleStore
from .store.series import SeriesStore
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


def make_services(environment):
    """Makes everything the calls use, from the environment's settings."""
    auth = make_auth(environment)
    time_zone = read_time_zone(environment)
    keyring = Keyring.from_environment(environment)
    database = Database(environment.get("KEVINCAL_DB", DEFAULT_DATABASE), keyring)
    changes = ChangeStore(database)
    calendars = CalendarStore(database, changes)
    events = EventStore(database, changes, calendars)
    return Services(
        auth=auth,
        database=database,
        people=PeopleStore(database, changes, time_zone),
        calendars=calendars,
        events=events,
        series=SeriesStore(database, events),
        importer=Importer(database, calendars, events),
        exporter=Exporter(database, calendars, events),
        changes=changes,
        answers=AnswerStore(database),
        metrics=Registry(),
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

    def stop(_signal_number, _frame):
        # shutdown() waits for serve_forever(), which runs on this thread.
        threading.Thread(target=api_server.shutdown, daemon=True).start()

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    log("started", port=api_server.server_port)
    api_server.serve_forever()
    metrics_server.shutdown()
    housekeeping.stop()
    services.database.close()
    log("stopped")


if __name__ == "__main__":
    main()
