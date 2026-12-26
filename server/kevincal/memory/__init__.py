"""Tells Kevin about a person's plans, so that he can remember and remind."""


class InboxDown(Exception):
    """Kevin's inbox can't be asked now. Everything else still works."""


class SharedLogin(Exception):
    """Several people use this login, so Kevin keeps nothing for it."""
