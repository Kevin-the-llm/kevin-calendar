"""Tests that a feed's address can't be a way into the home network."""

import datetime
import http.server
import ipaddress
import ssl
import tempfile
import threading
import unittest
from pathlib import Path
from unittest import mock

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import NameOID

from kevincal.feeds import fetcher
from kevincal.feeds.fetcher import FeedFetcher, FeedProblem, is_public, make_tls_context, parse_allowed_hosts

FILE = b"BEGIN:VCALENDAR\r\nEND:VCALENDAR\r\n"
HOST = "feeds.example.com"


def make_certificate(folder):
    """Writes a certificate for HOST that is its own CA. Returns its file."""
    key = ec.generate_private_key(ec.SECP256R1())
    name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, HOST)])
    now = datetime.datetime.now(datetime.UTC)
    certificate = (
        x509.CertificateBuilder().subject_name(name).issuer_name(name).public_key(key.public_key())
        .serial_number(1).not_valid_before(now - datetime.timedelta(days=1))
        .not_valid_after(now + datetime.timedelta(days=1))
        .add_extension(x509.SubjectAlternativeName([x509.DNSName(HOST)]), critical=False)
        .add_extension(x509.BasicConstraints(ca=True, path_length=None), critical=True)
        .add_extension(x509.SubjectKeyIdentifier.from_public_key(key.public_key()), critical=False)
        .sign(key, hashes.SHA256()))
    path = Path(folder) / "certificate.pem"
    path.write_bytes(
        certificate.public_bytes(serialization.Encoding.PEM)
        + key.private_bytes(
            serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
    return str(path)


class FeedRequest(http.server.BaseHTTPRequestHandler):
    """Answers as the path says."""

    def log_message(self, *_args):
        """Keeps the tests' output short."""

    def do_GET(self):
        self.server.seen_headers.append(self.headers)
        if self.path == "/redirect-home":
            self._send(302, {"Location": "https://192.168.1.1/secret"})
        elif self.path == "/redirect-forever":
            self._send(302, {"Location": "/redirect-forever"})
        elif self.path == "/moved":
            self._send(302, {"Location": "/calendar.ics?key=1%20a"})
        elif self.path == "/drip":
            self._drip()
        elif self.path == "/large":
            self._send(200, body=b"x" * (fetcher.MOST_BYTES + 1))
        elif self.path == "/private":
            self._send(403)
        elif self.path != "/calendar.ics?key=1%20a":
            self._send(404)
        elif self.headers.get("If-None-Match") == '"one"':
            self._send(304)
        else:
            self._send(200, {"ETag": '"one"'}, FILE)

    def _send(self, status, headers=None, body=b""):
        self.send_response(status)
        for name, value in (headers or {}).items():
            self.send_header(name, value)
        self.end_headers()
        try:
            self.wfile.write(body)
        except OSError:
            pass  # The fetcher stops at its limit.

    def _drip(self):
        """Sends a byte now and then, so that no single read takes long."""
        self.send_response(200)
        self.end_headers()
        while not self.server.is_stopping.wait(0.05):
            try:
                self.wfile.write(b"x")
            except OSError:
                return


class FetcherTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        folder = tempfile.TemporaryDirectory()
        cls.addClassCleanup(folder.cleanup)
        certificate = make_certificate(folder.name)
        cls.tls_context = make_tls_context(certificate)
        cls.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), FeedRequest)
        cls.server.daemon_threads = True
        cls.server.seen_headers = []
        cls.server.is_stopping = threading.Event()
        server_context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        server_context.load_cert_chain(certificate)
        cls.server.socket = server_context.wrap_socket(cls.server.socket, server_side=True)
        threading.Thread(target=cls.server.serve_forever, args=(0.01,), daemon=True).start()
        cls.addClassCleanup(cls.server.server_close)
        cls.addClassCleanup(cls.server.shutdown)
        cls.addClassCleanup(cls.server.is_stopping.set)

    def make_fetcher(self, allowed_hosts=(HOST,), address="127.0.0.1"):
        """Makes a fetcher for which every name has this address."""
        def look_up(_host, port, proto):
            return [(None, None, proto, "", (address, port))]
        return FeedFetcher(self.tls_context, frozenset(allowed_hosts), look_up)

    def url(self, path, host=HOST):
        """Returns an address on the server of this test."""
        return f"https://{host}:{self.server.server_port}{path}"

    def assert_problem(self, kind, url, feed_fetcher=None):
        """Checks why an address can't be read."""
        with self.assertRaises(FeedProblem) as caught:
            (feed_fetcher or self.make_fetcher()).fetch(url)
        self.assertEqual(caught.exception.kind, kind)
        self.assertIn(kind, fetcher.PROBLEMS)

    def test_reads_a_file_and_asks_only_for_a_newer_one(self):
        url = self.url("/calendar.ics?key=1 a").replace("https", "webcal")
        file = self.make_fetcher().fetch(url)
        self.assertEqual((file.content, file.etag), (FILE, '"one"'))
        self.assertIsNone(self.make_fetcher().fetch(url, file.etag))

    def test_follows_a_redirect_within_the_same_server(self):
        for scheme in ("https", "webcal", "webcals"):
            with self.subTest(scheme=scheme):
                url = self.url("/moved").replace("https", scheme)
                self.assertEqual(self.make_fetcher().fetch(url).content, FILE)

    def test_a_request_says_nothing_about_the_person(self):
        self.make_fetcher().fetch(self.url("/calendar.ics?key=1%20a"))
        sent = {name.lower() for name in self.server.seen_headers[-1]}
        self.assertEqual(sent, {"host", "user-agent", "accept", "accept-encoding"})

    def test_a_name_with_an_address_at_home_is_refused(self):
        for address in ("127.0.0.1", "192.168.1.1", "10.0.0.8", "169.254.169.254", "100.64.0.1", "::1", "fd00::1"):
            with self.subTest(address=address):
                feed_fetcher = self.make_fetcher(allowed_hosts=(), address=address)
                self.assert_problem("private_address", f"https://{HOST}/", feed_fetcher)

    def test_names_and_ports_at_home_are_refused_without_a_lookup(self):
        feed_fetcher = FeedFetcher(self.tls_context, look_up=mock.Mock(side_effect=AssertionError))
        for url in ("https://localhost/", "https://nas/", "https://nas.local./", "https://example.com:8443/"):
            with self.subTest(url=url):
                self.assert_problem("private_address", url, feed_fetcher)

    def test_a_redirect_to_home_is_refused(self):
        real_answer = [(None, None, 6, "", ("192.168.1.1", 443))]
        feed_fetcher = self.make_fetcher()
        look_up = feed_fetcher.look_up
        feed_fetcher.look_up = (
            lambda host, port, proto: real_answer if host == "192.168.1.1" else look_up(host, port, proto))
        self.assert_problem("private_address", self.url("/redirect-home"), feed_fetcher)

    def test_only_https_addresses_without_a_password_are_read(self):
        urls = ("http://example.com/", "file:///etc/passwd", "https://a:b@example.com/", "https://", "https://a:x/", "x")
        for url in urls:
            with self.subTest(url=url):
                self.assert_problem("bad_address", url)

    def test_says_what_is_wrong(self):
        self.assert_problem("nothing_there", self.url("/other"))
        self.assert_problem("login_needed", self.url("/private"))
        self.assert_problem("too_many_redirects", self.url("/redirect-forever"))
        self.assert_problem("too_large", self.url("/large"))

    def test_the_certificate_must_be_the_one_of_the_name(self):
        feed_fetcher = self.make_fetcher(allowed_hosts=("other.example.com",))
        self.assert_problem("unreachable", self.url("/calendar.ics", host="other.example.com"), feed_fetcher)

    def test_a_server_that_sends_one_byte_at_a_time_is_cut_off(self):
        with mock.patch.object(fetcher, "MOST_SECONDS", 0.3):
            self.assert_problem("too_slow", self.url("/drip"))

    def test_an_ipv6_address_can_not_hide_one_at_home(self):
        for address in ("::ffff:192.168.1.1", "64:ff9b::c0a8:101", "2002:c0a8:101::1", "fe80::1%eth0"):
            self.assertFalse(is_public(address), address)
        self.assertTrue(is_public("2606:2800:220:1:248:1893:25c8:1946"))
        self.assertTrue(is_public(str(ipaddress.ip_address("93.184.215.14"))))

    def test_reads_the_list_of_allowed_hosts(self):
        self.assertEqual(parse_allowed_hosts(" NAS.lan, ,cloud.lan"), {"nas.lan", "cloud.lan"})


if __name__ == "__main__":
    unittest.main()
