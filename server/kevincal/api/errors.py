"""The answers that stop a call early."""


class ApiError(Exception):
    """Ends the call with this status. The message is shown to the person.

    more_fields are sent next to the message."""

    def __init__(self, status, message, code=None, headers=None, more_fields=None):
        super().__init__(message)
        self.status = status
        self.message = message
        self.code = code
        self.headers = headers or {}
        self.more_fields = more_fields or {}


def bad_request(message):
    """The request is not valid."""
    return ApiError(400, message)


def not_found():
    """There is no such thing, or the person may not see it."""
    return ApiError(404, "not found")


def read_only():
    """The calendar comes from somewhere else, so it can't be changed here."""
    return ApiError(403, "Nobody can change this calendar here. It comes from somewhere else.", code="read_only")


def not_allowed():
    """The person can see it, but not do this with it."""
    return ApiError(403, "You can see this calendar but not change it.", code="not_allowed")


def not_the_organizer():
    """Someone else invites the guests."""
    return ApiError(403, "Only the person who invites can do this.", code="not_the_organizer")


def kevin_off():
    """The person doesn't want Kevin's help."""
    return ApiError(403, "You switched Kevin off.", code="kevin_off")


def shared_login():
    """Kevin's memory can't be on for a login that several people use."""
    return ApiError(
        403, "Several people use this login, so Kevin keeps nothing for it.", code="shared_login")


def kevin_busy():
    """Kevin can't answer, and everything else still works."""
    return ApiError(
        503, "Kevin is busy. Try again in a minute.", code="kevin_busy", headers={"Retry-After": "30"})


def no_such_task():
    """Kevin Tasks doesn't have the task, or this home has no Kevin Tasks."""
    return ApiError(404, "This task isn't there any more.", code="no_such_task")


def tasks_not_used():
    """Kevin Tasks makes nothing for somebody who never opened it."""
    return ApiError(
        403, "Open Kevin Tasks once first. Then you can add tasks here.", code="tasks_not_used")


def tasks_down():
    """Kevin Tasks doesn't answer, and everything else still works."""
    return ApiError(
        503, "Kevin Tasks can't be reached right now. Try again in a minute.",
        code="tasks_down", headers={"Retry-After": "30"})


def sign_in_again():
    """The login is missing, expired or not one of the owners'."""
    return ApiError(401, "sign in again")


def login_check_down():
    """LibreChat could not be asked. The app must not sign the person out."""
    return ApiError(
        503, "Can't check your login right now. Try again in a minute.",
        code="login_check_down", headers={"Retry-After": "30"})


def google_sign_in():
    """Google wants a new access token. The person's Kevin login is fine."""
    return ApiError(400, "Google asks you to sign in again.", code="google_sign_in")


def google_setup_wrong():
    """Whoever runs this server has to look at its ID and secret."""
    return ApiError(502, "Google doesn't take this server's own key. Check its Google settings.")


def google_down():
    """Google doesn't answer, and everything else still works."""
    return ApiError(502, "Google can't be reached right now. Try again in a minute.", code="google_down")
