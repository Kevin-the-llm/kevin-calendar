"""An answer that is a file and not JSON."""

import dataclasses
import urllib.parse

CALENDAR_TYPE = "text/calendar; charset=utf-8"


@dataclasses.dataclass
class FileAnswer:
    """The bytes of a file, and what a browser saves them as."""

    content: bytes
    content_type: str
    name: str

    def disposition(self):
        """Returns the Content-Disposition. A name can have any letters."""
        return f"attachment; filename*=UTF-8''{urllib.parse.quote(self.name, safe='')}"
