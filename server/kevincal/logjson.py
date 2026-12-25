"""One JSON line per event to stdout.

The rule: no titles, places, names or addresses in a log line. Pass ids
through hide_id() before logging them.
"""

import datetime
import hashlib
import hmac
import json
import os
import secrets
import sys

# Keyed, so nobody with log access can test guesses such as "is this Alex?".
# Without a key from the environment, hidden ids only match within one run.
_LOG_KEY = os.environ.get("KEVINCAL_LOG_KEY", "").encode() or secrets.token_bytes(32)


def hide_id(value):
    """Returns a short, stable stand-in for an id in a log line."""
    return hmac.new(_LOG_KEY, value.encode(), hashlib.sha256).hexdigest()[:16]


def log(event, **fields):
    """Writes one log line."""
    now = datetime.datetime.now(datetime.timezone.utc)
    line = {"ts": now.isoformat(timespec="seconds"), "event": event, **fields}
    sys.stdout.write(json.dumps(line, default=str) + "\n")
    sys.stdout.flush()
