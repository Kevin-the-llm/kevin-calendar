"""Sends the reminders that people want as an email."""


class MailDown(Exception):
    """The mail server can't be reached, or doesn't take the mail."""
