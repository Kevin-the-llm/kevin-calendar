"""The answers of the CalDAV calls."""

import dataclasses

from .dav_xml import DAV, make_element, write_xml

XML_TYPE = "application/xml; charset=utf-8"

# What this service can do, for apps that look here first.
DAV_HEADERS = {"DAV": "1, 3, calendar-access"}


@dataclasses.dataclass
class DavAnswer:
    """The bytes of an answer that is not JSON."""

    content: bytes = b""
    content_type: str = "text/plain; charset=utf-8"
    headers: dict = dataclasses.field(default_factory=lambda: dict(DAV_HEADERS))


class DavProblem(Exception):
    """Ends a CalDAV call with this status. condition is the element that says why,
    or None."""

    def __init__(self, status, condition=None, headers=None):
        super().__init__(status)
        self.status = status
        self.condition = condition
        self.headers = headers or {}

    def answer(self):
        """Returns the DavAnswer."""
        headers = {**DAV_HEADERS, **self.headers}
        if self.condition is None:
            return DavAnswer(headers=headers)
        error = make_element(DAV + "error", children=[make_element(self.condition)])
        return DavAnswer(write_xml(error), XML_TYPE, headers)


def answer_multistatus(responses, sync_token=None):
    """Returns what a call answers that is about several addresses."""
    multistatus = make_element(DAV + "multistatus", children=responses)
    if sync_token is not None:
        multistatus.append(make_element(DAV + "sync-token", sync_token))
    return 207, DavAnswer(write_xml(multistatus), XML_TYPE)


def ask_for_app_password():
    """The app has no password, or one that doesn't work."""
    return DavProblem(401, headers={"WWW-Authenticate": 'Basic realm="Kevin Calendar", charset="UTF-8"'})
