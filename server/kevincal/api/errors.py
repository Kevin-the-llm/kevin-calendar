"""The answers that stop a call early."""


class ApiError(Exception):
    """Ends the call with this status. The message is shown to the person."""

    def __init__(self, status, message, code=None, headers=None):
        super().__init__(message)
        self.status = status
        self.message = message
        self.code = code
        self.headers = headers or {}


def bad_request(message):
    """The request is not valid."""
    return ApiError(400, message)


def sign_in_again():
    """The login is missing, expired or not one of the owners'."""
    return ApiError(401, "sign in again")


def login_check_down():
    """LibreChat could not be asked. The app must not sign the person out."""
    return ApiError(
        503, "Can't check your login right now. Try again in a minute.",
        code="login_check_down", headers={"Retry-After": "30"})
