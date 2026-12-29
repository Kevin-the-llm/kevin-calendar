"""Swaps the one-time code from a person's phone for a token that reads calendars.

Google does that only for a server that also has the secret of its own client there.
So nobody else's server can use this app's name at Google.
"""

import http.client
import json
import urllib.error
import urllib.parse
import urllib.request

from . import GoogleDown, GoogleRefused, GoogleSetupWrong

TOKEN_URL = "https://oauth2.googleapis.com/token"
READ_SCOPE = "https://www.googleapis.com/auth/calendar.readonly"
MOST_ANSWER_BYTES = 64 * 1024
TIMEOUT_SECONDS = 20


class GoogleCodeExchange:
    """This server's own client at Google. open_url must not follow redirects,
    because a redirect would take the secret along."""

    def __init__(self, client_id, client_secret, open_url):
        self.client_id = client_id
        self._client_secret = client_secret
        self._open_url = open_url

    def get_access_token(self, code):
        """Returns a token for about an hour. A lasting key that Google may send with
        it is not kept, because an import reads only once."""
        answer = self._send({
            "grant_type": "authorization_code",
            "code": code,
            "client_id": self.client_id,
            "client_secret": self._client_secret,
            # The phone's code has no redirect address, and Google wants that said.
            "redirect_uri": "",
        })
        if READ_SCOPE not in str(answer.get("scope", "")).split():
            raise GoogleRefused()
        access_token = answer.get("access_token")
        if not isinstance(access_token, str) or not access_token:
            raise GoogleDown()
        return access_token

    def _send(self, form):
        """Returns Google's answer to a form."""
        request = urllib.request.Request(TOKEN_URL, data=urllib.parse.urlencode(form).encode())
        try:
            with self._open_url(request, timeout=TIMEOUT_SECONDS) as response:
                answer = json.loads(response.read(MOST_ANSWER_BYTES))
        except urllib.error.HTTPError as error:
            with error:
                raise _explain(error) from None
        except (OSError, http.client.HTTPException, ValueError):
            raise GoogleDown() from None
        if not isinstance(answer, dict):
            raise GoogleDown()
        return answer


def _explain(error):
    """Returns the exception for an HTTP error of Google."""
    if error.code not in (400, 401, 403):
        return GoogleDown()
    try:
        reason = json.loads(error.read(MOST_ANSWER_BYTES))["error"]
    except (OSError, http.client.HTTPException, ValueError, KeyError, TypeError):
        return GoogleDown()
    if reason == "invalid_grant":
        return GoogleRefused()
    return GoogleSetupWrong()
