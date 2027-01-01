"""The calls of milestone 1, over HTTP."""

import contextlib
import io
import unittest

from openapi_schema_validator import OAS30Validator

from tests.service_for_tests import ALEX, SAM, ServiceForTests
from tests.test_contracts import load_spec


class ApiTestCase(unittest.TestCase):
    """Starts a service, and keeps its log lines out of the test output."""

    def setUp(self):
        self.log_output = io.StringIO()
        capture = contextlib.redirect_stdout(self.log_output)
        capture.__enter__()
        self.addCleanup(capture.__exit__, None, None, None)
        self.service = ServiceForTests(self)

    def assert_matches_schema(self, body, schema_name):
        """Checks an answer against the API file."""
        spec = load_spec()
        schema = {
            "$ref": f"#/components/schemas/{schema_name}",
            "components": spec["components"],
        }
        OAS30Validator(schema).validate(body)


class LoginTest(ApiTestCase):
    def test_health_needs_no_login(self):
        self.assertEqual(self.service.call("GET", "/v1/health", token=None), (200, {"ok": True}))

    def test_a_call_without_a_known_login_is_refused(self):
        for token in (None, "nobody"):
            with self.subTest(token=token):
                status, body = self.service.call("GET", "/v1/me", token=token)
                self.assertEqual((status, body), (401, {"error": "sign in again"}))

    def test_a_login_that_cannot_be_checked_is_not_a_sign_out(self):
        self.service.auth.is_down = True
        status, body = self.service.call("GET", "/v1/me")
        self.assertEqual(status, 503)
        self.assertEqual(body["code"], "login_check_down")


class MeTest(ApiTestCase):
    def test_the_household_is_the_others_who_have_signed_in(self):
        _status, body = self.service.call("GET", "/v1/me")
        self.assertEqual(body, {
            "user": {"id": ALEX.id, "name": "Alex"}, "household": [], "offers_family": True,
            "google_client_id": None, "video_call_site": None})
        self.service.call("GET", "/v1/me", token="sam")
        _status, body = self.service.call("GET", "/v1/me")
        self.assertEqual(body["household"], [{"id": SAM.id, "name": "Sam"}])
        self.assert_matches_schema(body, "Me")

    def test_someone_no_longer_an_owner_leaves_the_household(self):
        self.service.call("GET", "/v1/me", token="sam")
        del self.service.auth.people_by_token["sam"]
        _status, body = self.service.call("GET", "/v1/me")
        self.assertEqual(body["household"], [])


class ConnectionTest(ApiTestCase):
    def test_a_post_quantum_connection_over_the_vpn(self):
        headers = {"X-SSL-Curve": "X25519MLKEM768", "X-Real-IP": "10.13.13.4"}
        status, body = self.service.call("GET", "/v1/connection", headers=headers)
        self.assertEqual(status, 200)
        self.assertEqual(body, {"tls_group": "X25519MLKEM768", "post_quantum": True, "via": "vpn"})

    def test_a_connection_the_ingress_says_nothing_about(self):
        _status, body = self.service.call("GET", "/v1/connection")
        self.assertEqual(body, {"tls_group": "unknown", "post_quantum": False, "via": "home"})
        self.assert_matches_schema(body, "Connection")


class SettingsTest(ApiTestCase):
    def test_new_people_get_the_servers_zone(self):
        _status, body = self.service.call("GET", "/v1/settings")
        self.assertEqual(body["time_zone"], "Europe/Paris")
        self.assert_matches_schema(body, "Settings")

    def test_a_change_keeps_the_other_settings(self):
        self.service.call("PUT", "/v1/settings", {"theme": "dark"})
        status, body = self.service.call("PUT", "/v1/settings", {"week_start": "sunday"})
        self.assertEqual(status, 200)
        self.assertEqual((body["theme"], body["week_start"]), ("dark", "sunday"))
        self.assertEqual(self.service.call("GET", "/v1/settings"), (200, body))

    def test_settings_belong_to_one_person(self):
        self.service.call("PUT", "/v1/settings", {"theme": "dark"})
        _status, body = self.service.call("GET", "/v1/settings", token="sam")
        self.assertEqual(body["theme"], "system")

    def test_the_secondary_zone_can_be_removed(self):
        self.service.call("PUT", "/v1/settings", {"secondary_time_zone": "America/New_York"})
        _status, body = self.service.call("PUT", "/v1/settings", {"secondary_time_zone": None})
        self.assertIsNone(body["secondary_time_zone"])

    def test_the_world_clock_keeps_its_order(self):
        zones = ["Asia/Tokyo", "America/New_York"]
        _status, body = self.service.call("PUT", "/v1/settings", {"world_clock": zones})
        self.assertEqual((body["world_clock"], body["third_time_zone"]), (zones, None))

    def test_wrong_values_are_refused(self):
        wrong_changes = [
            {"world_clock": "Asia/Tokyo"},
            {"world_clock": ["Mars/Olympus"]},
            {"world_clock": ["Asia/Tokyo", "Asia/Tokyo"]},
            {"world_clock": ["Asia/Tokyo"] * 11},
            {"time_zone": "Mars/Olympus"},
            {"time_zone": None},
            {"week_start": "friday"},
            {"custom_view_days": 8},
            {"custom_view_days": 3.0},
            {"event_length_minutes": 0},
            {"event_length_minutes": True},
            {"show_weekends": "yes"},
            ["theme"],
        ]
        for change in wrong_changes:
            with self.subTest(change=change):
                status, body = self.service.call("PUT", "/v1/settings", change)
                self.assertEqual(status, 400)
                self.assert_matches_schema(body, "Error")

    def test_an_unknown_setting_is_ignored(self):
        status, body = self.service.call("PUT", "/v1/settings", {"from_a_newer_app": 1})
        self.assertEqual(status, 200)
        self.assertNotIn("from_a_newer_app", body)


class PlumbingTest(ApiTestCase):
    def test_a_path_the_api_does_not_have(self):
        self.assertEqual(self.service.call("GET", "/v1/nothing")[0], 404)

    def test_a_method_the_path_does_not_have(self):
        self.assertEqual(self.service.call("DELETE", "/v1/settings")[0], 405)

    def test_a_body_that_is_not_json(self):
        headers = {"Content-Type": "text/plain"}
        self.assertEqual(self.service.call("PUT", "/v1/settings", {}, headers=headers)[0], 400)

    def test_log_lines_hold_no_name_or_address(self):
        self.service.call("GET", "/v1/me")
        # A second call: the first one's line is written after its answer.
        self.service.call("GET", "/v1/me")
        self.assertIn("/v1/me", self.log_output.getvalue())
        self.assertNotIn("alex", self.log_output.getvalue().lower())

    def test_requests_are_counted_by_route(self):
        self.service.call("GET", "/v1/me")
        self.service.call("GET", "/v1/me")
        text = self.service.services.metrics.text()
        self.assertIn('kevincal_http_requests_total{route="/v1/me",code="200"}', text)


if __name__ == "__main__":
    unittest.main()
