"""What each role may see and do. A role belongs to one person in one calendar."""

import dataclasses

from .birthdays import EVENT

# Who may share a calendar, change it, and see the private events in it.
ROLES_THAT_MANAGE = ("owner", "manage")

ROLES_THAT_WRITE = ("owner", "manage", "write")

# What someone can be given. A calendar's owner is its maker.
SHARED_ROLES = ("manage", "write", "read", "freebusy")
SHARED_ROLES_OF_SUBSCRIPTIONS = ("read", "freebusy")


def sees_details(role, event):
    """Returns whether a role sees more of an event than when it is."""
    if role in ROLES_THAT_MANAGE:
        return True
    return role in ("write", "read") and event.visibility != "private"


def hide_details(role, event):
    """Returns an event as a role sees it. The times and the repeat rule stay."""
    if sees_details(role, event):
        return event
    return dataclasses.replace(
        event,
        title="Busy" if event.busy else "Free",
        description="",
        location="",
        video_link="",
        colour=None,
        attachments=(),
        visibility="private",
        kind=EVENT,
        birth_year=None)
