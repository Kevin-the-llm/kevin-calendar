"""Reads a person's calendars at Google, with a token that their phone lends us."""


class GoogleRefused(Exception):
    """Google doesn't take the access token, or it may not read calendars."""


class GoogleDown(Exception):
    """Google can't be reached, is too slow, or has a problem of its own."""
