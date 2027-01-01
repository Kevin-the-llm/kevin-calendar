"""The links of video calls."""

import re

LONGEST_LINK = 2000

# A link goes into files and opens with one tap, so it is never http or a script.
LINK = re.compile(r"https://[^\s<>\"]+")


def is_video_link(text):
    """Returns whether a text can be the link of a video call."""
    return len(text) <= LONGEST_LINK and LINK.fullmatch(text) is not None


def read_call_site(address):
    """Returns the site where any name is a new call, with a slash at its end.

    Returns None without one."""
    if not address:
        return None
    if not is_video_link(address) or "?" in address or "#" in address:
        raise SystemExit("KEVINCAL_VIDEO_CALL_SITE must be a plain https:// address.")
    return address.rstrip("/") + "/"
