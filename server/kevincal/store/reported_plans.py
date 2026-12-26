"""Which plans Kevin's inbox has, and as what. The words are not kept."""

import dataclasses


@dataclasses.dataclass(frozen=True)
class ReportedPlan:
    """A plan as the inbox got it. ends is a UTC moment."""

    content_key: str
    ends: str


class ReportedPlanStore:
    """Reads and writes the reported_plans table."""

    def __init__(self, database):
        self.database = database

    def make_content_key(self, text):
        """Returns a token that is the same for the same text."""
        return self.database.keyring.blind("plan", text)

    def list(self, user_id):
        """Returns {plan id: ReportedPlan} for a person."""
        rows = self.database.rows(
            "SELECT plan_id, content_key, ends FROM reported_plans WHERE user_id = ?", (user_id,))
        return {row["plan_id"]: ReportedPlan(row["content_key"], row["ends"]) for row in rows}

    def save(self, user_id, plan_id, content_key, ends):
        """Keeps that the inbox has a plan."""
        self.database.execute(
            "INSERT OR REPLACE INTO reported_plans (user_id, plan_id, content_key, ends) "
            "VALUES (?, ?, ?, ?)", (user_id, plan_id, content_key, ends))

    def forget(self, user_id, plan_id):
        """Removes a plan that is over, or that the inbox knows is gone."""
        self.database.execute(
            "DELETE FROM reported_plans WHERE user_id = ? AND plan_id = ?", (user_id, plan_id))

    def forget_person(self, user_id):
        """Removes all of a person's plans."""
        self.database.execute("DELETE FROM reported_plans WHERE user_id = ?", (user_id,))
