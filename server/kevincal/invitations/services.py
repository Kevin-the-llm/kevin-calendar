"""Makes the parts that work with invitations."""

import dataclasses

from ..kevin_mail import KevinMail
from .answering import Answers
from .home_guests import HomeGuests
from .organizing import GuestList
from .receiving import Invitations


@dataclasses.dataclass
class InvitationServices:
    """What the calls about guests use. kevin_mail is None without Kevin Email."""

    guest_list: GuestList
    received: Invitations
    answers: Answers
    kevin_mail: KevinMail | None


def make_invitation_services(auth, database, calendars, events, importer, exporter, people, kevin_mail):
    """Returns the InvitationServices over the stores."""
    received = Invitations(database, calendars, events, importer, people)
    home_guests = HomeGuests(auth, people, received)
    return InvitationServices(
        guest_list=GuestList(database, events, exporter, home_guests, kevin_mail),
        received=received,
        answers=Answers(database, events, exporter, received, home_guests, kevin_mail),
        kevin_mail=kevin_mail)
