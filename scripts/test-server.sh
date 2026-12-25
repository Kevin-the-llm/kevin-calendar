#!/bin/sh
# Runs the server's tests in the same Python image the service ships
# in, so they see the same OpenSSL and SQLite.
#   scripts/test-server.sh
set -e
cd "$(dirname "$0")/.."

if [ ! -f server/Dockerfile ]; then
    echo "No server/Dockerfile yet: nothing to test."
    exit 0
fi

python_image=$(awk '/^FROM python:/ {print $2}' server/Dockerfile)

docker run --rm --volume "$PWD:/src" --workdir /src/server "$python_image" sh -c '
    apk add --no-cache tzdata >/dev/null
    pip install --quiet --no-cache-dir -r requirements.txt -r requirements-dev.txt
    python -m unittest discover -s tests
'
