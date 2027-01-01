"""Checks that shared/api holds together.

The app's tests parse the same example files, so both sides agree on the JSON.
"""

import functools
import json
import unittest
from pathlib import Path

import yaml
from openapi_schema_validator import OAS30Validator
from openapi_spec_validator import validate

API_FOLDER = Path(__file__).resolve().parents[2] / "shared" / "api"
HTTP_METHODS = {"get", "post", "put", "patch", "delete"}
WRITING_METHODS = HTTP_METHODS - {"get"}
IDEMPOTENCY_KEY = {"$ref": "#/components/parameters/IdempotencyKey"}
PATHS_WITHOUT_LOGIN = {"/v1/health", "/feeds/{token}.ics"}

# Kevin's other services make these calls, with a secret.
SERVICE_PATHS = {
    "/v1/service/plans",
    "/v1/service/search",
    "/v1/service/invitations",
    "/v1/service/invitations/look",
    "/v1/service/invitations/answer",
}

CALLS_WITHOUT_KEY = {
    # Doing these again changes nothing.
    ("/v1/import", "post"),
    # A file that came twice is in no event once, and leaves after a day.
    ("/v1/files", "post"),
    ("/v1/google/calendars", "post"),
    ("/v1/google/import", "post"),
    ("/v1/subscriptions/{id}/refresh", "post"),
    ("/v1/kevin/memory", "put"),
    # This reads another server, and nobody else could write until it answers.
    ("/v1/subscriptions", "post"),
    # The answers have a secret in them, which must not be kept.
    ("/v1/google/access", "post"),
    ("/v1/calendars/{id}/feed", "post"),
    ("/v1/app-passwords", "post"),
    # A second try only sends what is missing.
    ("/v1/events/{id}/invitations", "post"),
    ("/v1/events/{id}/answer", "post"),
    # These keep nothing.
    ("/v1/busy-times", "post"),
    ("/v1/kevin/quick-add", "post"),
    ("/v1/kevin/ask", "post"),
    # A second copy of a report does no harm.
    ("/v1/debug-reports", "post"),
}


@functools.cache
def load_spec():
    """Reads the API file."""
    return yaml.safe_load((API_FOLDER / "openapi.yaml").read_text())


def list_operations(spec):
    """Returns (path, method, operation) for every call in the API file."""
    operations = []
    for path, path_item in spec["paths"].items():
        for method, operation in path_item.items():
            if method in HTTP_METHODS:
                operations.append((path, method, operation))
    return operations


class ApiFileTest(unittest.TestCase):
    def setUp(self):
        self.spec = load_spec()

    def test_the_api_file_is_valid_openapi(self):
        validate(self.spec)

    def test_every_example_matches_the_schema_it_is_named_after(self):
        example_files = sorted((API_FOLDER / "examples").glob("*.json"))
        self.assertTrue(example_files)
        for example_file in example_files:
            with self.subTest(example=example_file.name):
                self.assertIn(example_file.stem, self.spec["components"]["schemas"])
                schema = {
                    "$ref": f"#/components/schemas/{example_file.stem}",
                    "components": self.spec["components"],
                }
                OAS30Validator(schema).validate(json.loads(example_file.read_text()))

    def test_every_other_call_needs_a_login(self):
        for path, method, operation in list_operations(self.spec):
            with self.subTest(path=path, method=method):
                if path in PATHS_WITHOUT_LOGIN:
                    self.assertEqual(operation["security"], [])
                    continue
                if path in SERVICE_PATHS:
                    self.assertEqual(operation["security"], [{"kevinService": []}])
                    continue
                self.assertNotIn("security", operation, "uses the global login")
                self.assertIn("401", operation["responses"])
                self.assertIn("503", operation["responses"])

    def test_every_write_can_be_sent_again(self):
        for path, method, operation in list_operations(self.spec):
            if path in SERVICE_PATHS:
                continue
            if method in WRITING_METHODS and (path, method) not in CALLS_WITHOUT_KEY:
                with self.subTest(path=path, method=method):
                    self.assertIn(IDEMPOTENCY_KEY, operation.get("parameters", []))


if __name__ == "__main__":
    unittest.main()
