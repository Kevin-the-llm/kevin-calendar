"""Reads a person's calendars at Google, with a token that lasts about an hour."""


class GoogleRefused(Exception):
    """Google doesn't take the access token, or it may not read calendars."""


class GoogleDown(Exception):
    """Google can't be reached, is too slow, or has a problem of its own."""


class GoogleSetupWrong(Exception):
    """Google doesn't take this server's own ID and secret."""
