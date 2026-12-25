"""The answers to writes, for an app that sends one again after a lost answer."""

import hashlib
import time

SECONDS_KEPT = 7 * 24 * 60 * 60


class AnswerStore:
    """Reads and writes the answers table. A key belongs to one person and call."""

    def __init__(self, database, clock=time.time):
        self.database = database
        self.clock = clock

    def name_call(self, method, path, body):
        """Returns what tells one write from another. Nobody can read the body
        back from it."""
        body_hash = hashlib.sha256(body).hexdigest()
        return f"{method} {path} {self.database.keyring.blind('answers', body_hash)}"

    def find(self, user_id, key, call):
        """Returns the (status, body) that this write got before, or None."""
        row = self.database.row(
            "SELECT status, data FROM answers WHERE user_id = ? AND key = ? AND call = ?",
            (user_id, key, call))
        if row is None:
            return None
        return row["status"], self.database.open_json(row["data"], _data_place(user_id, key))

    def save(self, user_id, key, call, status, body):
        """Keeps the answer to a write."""
        self.database.execute(
            "INSERT INTO answers (user_id, key, call, answered_at, status, data) VALUES (?, ?, ?, ?, ?, ?)",
            (user_id, key, call, int(self.clock()), status,
             self.database.seal_json(body, _data_place(user_id, key))))

    def forget_old(self):
        """Removes the answers that no app waits for any more."""
        self.database.execute(
            "DELETE FROM answers WHERE answered_at < ?", (int(self.clock()) - SECONDS_KEPT,))


def _data_place(user_id, key):
    """Returns where a sealed answer lives."""
    return f"answers:{user_id}:{key}:data"
