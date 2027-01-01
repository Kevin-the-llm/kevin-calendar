#!/usr/bin/env bash
# Temporary: does iOS trust a home CA, and does a shared .ics file open?
set -uxo pipefail
cd "$(dirname "$0")/.."
mkdir -p shots tls
cd tls
openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 300 -subj "/CN=try-ca" -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign"
openssl req -newkey rsa:2048 -nodes -keyout s.key -out s.csr -subj "/CN=localhost"
printf 'subjectAltName=DNS:localhost\nextendedKeyUsage=serverAuth\nbasicConstraints=CA:FALSE\n' > ext
openssl x509 -req -in s.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out s.pem -days 200 -extfile ext
cat > serve.py <<'P'
import http.server, ssl
server = http.server.HTTPServer(("127.0.0.1", 8443), http.server.SimpleHTTPRequestHandler)
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain("s.pem", "s.key")
server.socket = context.wrap_socket(server.socket, server_side=True)
server.serve_forever()
P
python3 serve.py > /dev/null 2>&1 &
server_pid=$!
cd ../app
id=$(xcrun simctl create try "iPhone 17"); xcrun simctl boot "$id"
flutter pub get --enforce-lockfile
xcrun simctl bootstatus "$id"
flutter test integration_test/try_tls_test.dart -d "$id" --dart-define=TRUSTED=false; echo "RESULT untrusted $?"
xcrun simctl keychain "$id" add-root-cert ../tls/ca.pem
flutter test integration_test/try_tls_test.dart -d "$id" --dart-define=TRUSTED=true; echo "RESULT trusted $?"
printf 'BEGIN:VCALENDAR\r\nX-WR-CALNAME:Choir\r\nBEGIN:VEVENT\r\nSUMMARY:Practice\r\nDTSTART:20270108T190000\r\nDTEND:20270108T200000\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n' > /tmp/choir.ics
(while ! grep -q READY /tmp/open.log 2>/dev/null; do sleep 2; done
 sleep 3; xcrun simctl openurl "$id" file:///tmp/choir.ics; echo "openurl $?"; sleep 6; xcrun simctl io "$id" screenshot ../shots/open.png) &
flutter test integration_test/try_open_test.dart -d "$id" 2>&1 | tee /tmp/open.log; echo "RESULT open ${PIPESTATUS[0]}"
xcrun simctl spawn "$id" log show --last 2m --style compact --predicate 'process == "Runner"' | tail -50
kill $server_pid
