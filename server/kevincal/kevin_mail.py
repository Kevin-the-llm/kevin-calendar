"""Lets Kevin Email send invitations from a person's own mailbox.

Kevin Email runs in the same cluster and knows the same logins, so a call carries
the login of the person who tapped Send. Without a person nothing can be sent.
"""

import http.client
import json
import urllib.error
import urllib.request

from .api.auth import check_service_url
from .logjson import log

MAX_ANSWER_BYTES = 4 * 1024 * 1024
READ_TIMEOUT_SECONDS = 5
# It hands the message to the person's own mail server first.
SEND_TIMEOUT_SECONDS = 45


class MailDown(Exception):
    """Nothing was sent. The text says why, for a person."""


class MaybeSent(Exception):
    """Kevin Email doesn't know whether the message went out."""


class KevinMail:
    """Makes calls for one person at a time. token is their login."""

    def __init__(self, url, open_url):
        check_service_url(url, "KEVINCAL_MAIL_URL")
        self.url = url.rstrip("/")
        self._open_url = open_url

    def find_account(self, token, address):
        """Returns (account id, address) of the mailbox to send from: the one with
        this address, or else the person's first. Raises MailDown."""
        answer = self._call("GET", "/v1/accounts", token, timeout=READ_TIMEOUT_SECONDS)
        try:
            accounts = [(account["id"], account["email"].lower()) for account in answer["accounts"]]
        except (KeyError, TypeError, AttributeError):
            raise MailDown("Kevin Email sent something else.") from None
        if not accounts:
            raise MailDown("Add your mailbox in Kevin Email first, so the invitations can be sent.")
        for account in accounts:
            if account[1] == address:
                return account
        return accounts[0]

    def list_contacts(self, token):
        """Returns the people that the person writes to, as the API has them."""
        answer = self._call("GET", "/v1/contacts", token, timeout=READ_TIMEOUT_SECONDS)
        try:
            return [
                {"address": contact["email"].lower(), "name": contact.get("name") or ""}
                for contact in answer["contacts"]]
        except (KeyError, TypeError, AttributeError):
            raise MailDown("Kevin Email sent something else.") from None

    def send(self, token, account_id, mail, key):
        """Sends one OutgoingMail. The same key never sends twice."""
        body = {
            "account_id": account_id,
            "to": [{"email": guest.address, "name": guest.name} for guest in mail.to],
            "subject": mail.subject,
            "body_text": mail.text,
            "calendar": {"method": mail.method, "ics": mail.ics},
        }
        self._call("POST", "/v1/send", token, body, {"Idempotency-Key": key}, SEND_TIMEOUT_SECONDS)

    def _call(self, method, path, token, body=None, more_headers=None, timeout=None):
        """Makes one call. Returns the JSON."""
        headers = {"Authorization": f"Bearer {token}", **(more_headers or {})}
        content = None
        if body is not None:
            content = json.dumps(body).encode()
            headers["Content-Type"] = "application/json"
        request = urllib.request.Request(self.url + path, content, headers, method=method)
        try:
            with self._open_url(request, timeout=timeout) as response:
                return json.loads(response.read(MAX_ANSWER_BYTES))
        except urllib.error.HTTPError as error:
            with error:
                message = _read_error(error)
            log("mail_refused", status=error.code)
            if error.code == 409:
                raise MaybeSent() from error
            raise MailDown(message) from error
        except (OSError, ValueError, http.client.HTTPException) as error:
            # A message that went out anyway isn't sent again: its key is the same.
            log("mail_down", error=type(error).__name__)
            raise MailDown("Kevin Email can't be reached right now.") from error


def _read_error(error):
    """Returns the words of Kevin Email for the person."""
    try:
        message = json.loads(error.read(MAX_ANSWER_BYTES))["error"]
    except (OSError, ValueError, KeyError, TypeError):
        message = None
    return message if isinstance(message, str) else "Kevin Email didn't take the message."
