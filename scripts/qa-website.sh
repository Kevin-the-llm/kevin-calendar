#!/usr/bin/env bash
# Runs the QA test (app/integration_test/qa_test.dart) against the website, in
# Chrome without a window. Needs Flutter, Chrome and its chromedriver.
#   scripts/qa-website.sh
set -euo pipefail

chromedriver_port=4444

stop_chromedriver() {
  kill "$chromedriver_pid"
}

# flutter drive fails at once if chromedriver does not answer yet.
wait_for_chromedriver() {
  curl --silent --show-error --fail --output /dev/null \
    --retry 30 --retry-delay 1 --retry-connrefused \
    "http://localhost:$chromedriver_port/status"
}

main() {
  cd "$(dirname "$0")/.."
  if [ ! -f app/integration_test/qa_test.dart ]; then
    echo "No app/integration_test/qa_test.dart yet: nothing to test."
    exit 0
  fi
  cd app
  flutter pub get --enforce-lockfile

  chromedriver --port="$chromedriver_port" &
  chromedriver_pid=$!
  trap stop_chromedriver EXIT
  wait_for_chromedriver

  # Built like the website that ships: a release build, with nothing loaded
  # from other hosts.
  flutter drive \
    --release \
    --no-web-resources-cdn \
    --driver=test_driver/integration_test.dart \
    --target=integration_test/qa_test.dart \
    --device-id=web-server \
    --browser-name=chrome \
    --driver-port="$chromedriver_port" \
    --headless
}

main "$@"
