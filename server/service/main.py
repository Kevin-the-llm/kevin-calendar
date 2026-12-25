"""The app's server. It only answers its health check until it has a job."""

import json
import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class RequestHandler(BaseHTTPRequestHandler):
    """Answers each request with JSON."""

    def do_GET(self):
        if self.path == "/healthz":
            self.send_json(200, {"status": "ok"})
        else:
            self.send_json(404, {"error": "not found"})

    def send_json(self, status, body):
        """Sends the body as JSON with the given HTTP status."""
        encoded_body = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(encoded_body)))
        self.end_headers()
        self.wfile.write(encoded_body)


def create_server(port):
    """Makes the HTTP server. Port 0 picks a free one."""
    return ThreadingHTTPServer(("", port), RequestHandler)


def main():
    """Serves until the process is stopped."""
    port = int(os.environ.get("PORT", "8080"))
    server = create_server(port)
    print(f"Listening on port {server.server_port}")
    server.serve_forever()


if __name__ == "__main__":
    main()
