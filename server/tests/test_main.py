import http.client
import json
import threading
import unittest

from service.main import create_server


class ServerTest(unittest.TestCase):
    def setUp(self):
        self.server = create_server(port=0)
        self.addCleanup(self.server.server_close)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.shutdown)

    def get(self, path):
        """Returns the status and the JSON body for one GET request."""
        connection = http.client.HTTPConnection("127.0.0.1", self.server.server_port)
        self.addCleanup(connection.close)
        connection.request("GET", path)
        response = connection.getresponse()
        return response.status, json.loads(response.read())

    def test_health_check_answers_ok(self):
        self.assertEqual(self.get("/healthz"), (200, {"status": "ok"}))

    def test_unknown_path_is_not_found(self):
        self.assertEqual(self.get("/nothing-here"), (404, {"error": "not found"}))


if __name__ == "__main__":
    unittest.main()
