"""The account at a mail server that the service sends from."""

import email.message
import email.utils
import smtplib

from . import MailDown

TIMEOUT_IN_SECONDS = 20

# A connection to this port is encrypted from its first byte. Any other starts
# open, and is encrypted before the login.
ENCRYPTED_PORT = 465


class Mailbox:
    """Sends one mail at a time, each over a connection of its own."""

    def __init__(self, host, port, user, password, sender, tls_context):
        self.host = host
        self.port = port
        self.user = user
        self.password = password
        self.sender = sender
        self.tls_context = tls_context

    def send(self, address, subject, text):
        """Sends a mail of plain text. Raises MailDown."""
        message = email.message.EmailMessage()
        message["From"] = self.sender
        message["To"] = address
        message["Subject"] = subject
        message["Date"] = email.utils.localtime()
        message["Message-ID"] = email.utils.make_msgid(domain=self.host)
        # Stops the "I'm on holiday" answers of other mailboxes.
        message["Auto-Submitted"] = "auto-generated"
        message.set_content(text)
        try:
            with self._connect() as server:
                server.login(self.user, self.password)
                server.send_message(message)
        except (smtplib.SMTPException, OSError) as problem:
            # The server's own words can hold the address, which must not be in a log.
            raise MailDown(type(problem).__name__) from None

    def _connect(self):
        """Opens an encrypted connection. Never sends anything over an open one."""
        if self.port == ENCRYPTED_PORT:
            return smtplib.SMTP_SSL(
                self.host, self.port, timeout=TIMEOUT_IN_SECONDS, context=self.tls_context)
        server = smtplib.SMTP(self.host, self.port, timeout=TIMEOUT_IN_SECONDS)
        try:
            server.starttls(context=self.tls_context)
        except BaseException:
            server.close()
            raise
        return server
