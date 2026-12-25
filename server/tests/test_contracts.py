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

    def test_every_call_but_health_needs_a_login(self):
        for path, method, operation in list_operations(self.spec):
            with self.subTest(path=path, method=method):
                if path == "/v1/health":
                    self.assertEqual(operation["security"], [])
                    continue
                self.assertNotIn("security", operation, "uses the global login")
                self.assertIn("401", operation["responses"])
                self.assertIn("503", operation["responses"])


if __name__ == "__main__":
    unittest.main()
