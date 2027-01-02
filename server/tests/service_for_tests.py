"""A running service with made-up people, for the API tests."""

import http.client
import json
import tempfile
import threading

from kevincal.api.auth import LoginCheckDown, user_id_for
from kevincal.api.connection import DEFAULT_VPN_NETWORKS, parse_networks
from kevincal.api.server import Services, make_api_server
from kevincal.feeds.subscriber import Subscriber
from kevincal.housekeeping import Housekeeping
from kevincal.invitations.services import make_invitation_services
from kevincal.kevin.choose import EventChooser
from kevincal.kevin.service import CalendarKevin
from kevincal.memory.plans import PlanFinder
from kevincal.memory.reporter import PlanReporter
from kevincal.metrics import Registry
from kevincal.models import Person
from kevincal.store.answers import AnswerStore
from kevincal.store.app_passwords import AppPasswordStore
from kevincal.store.busy_times import BusyTimes
from kevincal.store.calendars import CalendarStore
from kevincal.store.changes import ChangeStore
from kevincal.store.crypto import Keyring
from kevincal.store.database import Database
from kevincal.store.dav_objects import DavObjectStore
from kevincal.store.dav_writer import DavWriter
from kevincal.store.debug_reports import DebugReportStore
from kevincal.store.events import EventStore
from kevincal.store.exporter import Exporter
from kevincal.store.feed_tokens import FeedTokenStore
from kevincal.store.files import FileStore
from kevincal.store.google_links import GoogleLinkStore
from kevincal.store.importer import Importer
from kevincal.store.people import PeopleStore
from kevincal.store.reported_plans import ReportedPlanStore
from kevincal.store.series import SeriesStore
from kevincal.store.shares import ShareStore
from kevincal.store.subscriptions import SubscriptionStore
from kevincal.store.trash import TrashStore

SERVICE_SECRET = "s3cret"
STORE_KEY = bytes(range(32))
ALEX = Person(user_id_for("alex@example.com"), "Alex")
SAM = Person(user_id_for("sam@example.com"), "Sam")


class FakeAuth:
    """Knows Alex and Sam by the tokens "alex" and "sam"."""

    def __init__(self):
        self.people_by_token = {"alex": ALEX, "sam": SAM}
        self.is_down = False

    def person_for(self, token):
        if self.is_down:
            raise LoginCheckDown()
        return self.people_by_token.get(token)

    def is_owner(self, user_id):
        return user_id in [person.id for person in self.people_by_token.values()]


def run_housekeeping(service):
    """Does what the service does by itself once a day."""
    services = service.services
    Housekeeping(
        services.events, services.trash, services.files, services.changes, services.answers,
        services.dav_objects).run_once()


def make_database():
    """Makes an empty store in memory."""
    return Database(":memory:", Keyring(STORE_KEY))


class ServiceForTests:
    """The real API over an empty store, on a free port."""

    def __init__(self, test_case, kevin_mail=None):
        self.auth = FakeAuth()
        self.database = make_database()
        changes = ChangeStore(self.database)
        calendars = CalendarStore(self.database, changes)
        events = EventStore(self.database, changes, calendars)
        importer = Importer(self.database, calendars, events)
        exporter = Exporter(self.database, calendars, events)
        dav_objects = DavObjectStore(self.database, calendars, events, changes, exporter)
        subscriptions = SubscriptionStore(self.database, changes)
        people = PeopleStore(self.database, changes, "Europe/Paris")
        plans = PlanFinder(self.database, calendars, events, subscriptions)
        metrics = Registry()
        debug_folder = tempfile.TemporaryDirectory()
        test_case.addCleanup(debug_folder.cleanup)
        self.services = Services(
            auth=self.auth,
            database=self.database,
            people=people,
            calendars=calendars,
            shares=ShareStore(self.database, changes, calendars),
            events=events,
            series=SeriesStore(self.database, events),
            trash=TrashStore(self.database, events),
            importer=importer,
            exporter=exporter,
            subscriptions=subscriptions,
            subscriber=Subscriber(calendars, subscriptions, importer, fetcher=None, metrics=metrics),
            files=FileStore(self.database, calendars, events),
            feed_tokens=FeedTokenStore(self.database, changes, calendars),
            app_passwords=AppPasswordStore(self.database),
            dav_objects=dav_objects,
            dav_writer=DavWriter(self.database, calendars, events, importer, dav_objects),
            google_access=None,
            video_call_site=None,
            google=None,
            google_links=GoogleLinkStore(self.database, calendars),
            changes=changes,
            answers=AnswerStore(self.database),
            kevin=CalendarKevin(None, EventChooser(calendars, events), metrics),
            plan_reporter=PlanReporter(
                None, self.auth, people, changes, plans, ReportedPlanStore(self.database)),
            kevin_tasks=None,
            invitations=make_invitation_services(
                self.auth, self.database, calendars, events, importer, exporter, people, kevin_mail),
            busy_times=BusyTimes(calendars, events, people),
            service_secret=SERVICE_SECRET,
            debug_reports=DebugReportStore(debug_folder.name),
            metrics=metrics,
            vpn_networks=parse_networks(DEFAULT_VPN_NETWORKS))
        self.server = make_api_server(self.services, "127.0.0.1", 0)
        # A short poll, so each test stops its server at once.
        threading.Thread(target=self.server.serve_forever, args=(0.01,), daemon=True).start()
        test_case.addCleanup(self.database.close)
        test_case.addCleanup(self.server.server_close)
        test_case.addCleanup(self.server.shutdown)

    def call(self, method, path, body=None, token="alex", headers=None):
        """Makes one call. Returns the status and the JSON answer."""
        all_headers = dict(headers or {})
        if token:
            all_headers["Authorization"] = "Bearer " + token
        encoded_body = None
        if body is not None:
            encoded_body = json.dumps(body)
            all_headers.setdefault("Content-Type", "application/json")
        connection = http.client.HTTPConnection("127.0.0.1", self.server.server_port, timeout=10)
        try:
            connection.request(method, path, encoded_body, all_headers)
            response = connection.getresponse()
            return response.status, json.loads(response.read())
        finally:
            connection.close()
