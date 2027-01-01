"""Guests who live here. They get invitations without an email."""

from ..api.auth import user_id_for
from ..ical.reader import CannotRead
from ..logjson import log
from .receiving import Delivery


class HomeGuests:
    """Brings messages from one person here to another."""

    def __init__(self, auth, people, invitations):
        self.auth = auth
        self.people = people
        self.invitations = invitations

    def is_at_home(self, address):
        """Returns whether this is someone who uses this calendar server."""
        user_id = user_id_for(address)
        known_ids = [person.id for person in self.people.everyone()]
        return user_id in known_ids and self.auth.is_owner(user_id)

    def deliver(self, ics, organizer, guest):
        """Gives a guest an invitation, an update or a cancellation."""
        self._deliver(ics, organizer.address, guest.address)

    def deliver_answer(self, ics, organizer, guest_address):
        """Gives an organizer the answer of a guest."""
        self._deliver(ics, guest_address, organizer.address)

    def _deliver(self, ics, sender, receiver):
        """Puts a message into the calendar of the one who gets it."""
        delivery = Delivery(sender, receiver, is_verified=True, may_add=True)
        try:
            self.invitations.receive(user_id_for(receiver), ics, delivery)
        except CannotRead:
            # It is in their calendar already, and they deleted it.
            log("home_invitation_not_read")
