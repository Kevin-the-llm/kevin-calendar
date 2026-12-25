"""The logs that people send from the app when something went wrong.

One JSON file for each, in a folder next to the store, so whoever looks into it
can read them with `kubectl exec`. The app writes no words of events in its log.
Each line is cleaned here again, in case one slipped into the text of an error.
"""

import datetime
import json
import re
import secrets
import threading
from pathlib import Path

from ..times import format_utc

# The newest that are kept, of all people together.
REPORTS_KEPT = 50
REPORTS_LISTED = 20

EMAIL = re.compile(r"[\w.+-]+@[\w-]+(?:\.[\w-]+)+")
BEARER_TOKEN = re.compile(r"bearer\s+\S+", re.IGNORECASE)


def utc_now():
    """Returns the moment it is now."""
    return datetime.datetime.now(datetime.UTC)


class DebugReportStore:
    """Writes, reads and trims the reports in one folder."""

    def __init__(self, folder, reports_kept=REPORTS_KEPT, clock=utc_now):
        self.folder = Path(folder)
        self.reports_kept = reports_kept
        self.clock = clock
        self._lock = threading.Lock()
        self.folder.mkdir(mode=0o700, parents=True, exist_ok=True)

    def add(self, user_id, report):
        """Keeps a report, and returns it with its id and time."""
        received_at = self.clock()
        stored = {
            "id": f"dr_{secrets.token_hex(8)}",
            "received_at": format_utc(received_at),
            **report,
            "lines": [clean_line(line) for line in report["lines"]],
            "analysis": None,
        }
        with self._lock:
            self._write(received_at, user_id, stored)
            for old_file in self._newest_files()[self.reports_kept:]:
                old_file.unlink()
        return stored

    def add_analysis(self, report_id, analysis):
        """Adds what Kevin said about a report."""
        with self._lock:
            for file in self.folder.glob(f"*-{report_id}.json"):
                kept = json.loads(file.read_text(encoding="utf-8"))
                kept["report"]["analysis"] = analysis
                _write_whole(file, kept)

    def newest(self, user_id):
        """Returns the person's own reports, the newest first."""
        reports = []
        with self._lock:
            for file in self._newest_files():
                kept = json.loads(file.read_text(encoding="utf-8"))
                if kept["user_id"] == user_id:
                    reports.append(kept["report"])
        return reports[:REPORTS_LISTED]

    def _write(self, received_at, user_id, report):
        """The name starts with the time, so the names sort by age."""
        name = f"{received_at:%Y%m%dT%H%M%S%f}-{report['id']}.json"
        _write_whole(self.folder / name, {"user_id": user_id, "report": report})

    def _newest_files(self):
        return sorted(self.folder.glob("*.json"), reverse=True)


def clean_line(line):
    """Returns a line of a log without addresses and tokens."""
    return EMAIL.sub("[email]", BEARER_TOKEN.sub("Bearer [token]", line))


def _write_whole(file, content):
    """Writes a file under another name first, so nobody reads half of it."""
    unfinished = file.with_suffix(".tmp")
    unfinished.write_text(json.dumps(content, indent=1, ensure_ascii=False), encoding="utf-8")
    unfinished.replace(file)
