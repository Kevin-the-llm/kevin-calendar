"""Opens the file that a person chose: one calendar, or a ZIP of them."""

import dataclasses
import io
import zipfile
import zlib

from .colours import read_colour, read_own_colour
from .parts import NotACalendar, first_by_name, read_lines, split_file
from .texts import read_text
from .zones import ZoneFinder, find_by_name

MOST_BYTES_UNPACKED = 60 * 1024 * 1024
MOST_FILES = 200
ZIP_START = b"PK\x03\x04"
CALENDAR_ENDING = ".ics"


class UnreadableFile(ValueError):
    """The text says what is wrong with the file, for a person."""


@dataclasses.dataclass
class FoundCalendar:
    """A calendar in the file, with its events still as text."""

    name: str
    description: str
    time_zone: str | None
    colour: str | None
    groups: list
    zone_blocks: list

    def make_zone_finder(self, default_zone):
        """Returns what reads the zones of this calendar's events."""
        return ZoneFinder(self.zone_blocks, self.time_zone or default_zone)


def open_file(content, file_name):
    """Returns the calendars in the bytes of a file, in order."""
    if not content.startswith(ZIP_START):
        try:
            return [read_calendar(content, file_name)]
        except NotACalendar:
            raise UnreadableFile("This is not a calendar file. Choose an .ics file or a ZIP of them.") from None
    calendars = []
    for name, member_content in _unpack(content):
        try:
            calendars.append(read_calendar(member_content, name))
        except NotACalendar:
            continue
    if not calendars:
        raise UnreadableFile("There is no calendar in this ZIP file.")
    return calendars


def _unpack(content):
    """Goes through (name, bytes) of the calendar files in a ZIP."""
    problem = UnreadableFile("This ZIP file can't be opened.")
    bytes_left = MOST_BYTES_UNPACKED
    try:
        with zipfile.ZipFile(io.BytesIO(content)) as archive:
            members = [member for member in archive.infolist() if member.filename.lower().endswith(CALENDAR_ENDING)]
            if len(members) > MOST_FILES:
                raise UnreadableFile("There are too many calendars in this ZIP file.")
            for member in members:
                # What a ZIP says about its sizes can be wrong.
                with archive.open(member) as file:
                    unpacked = file.read(bytes_left + 1)
                bytes_left -= len(unpacked)
                if bytes_left < 0:
                    raise UnreadableFile("This ZIP file is too large when it is unpacked.")
                yield member.filename, unpacked
    except (zipfile.BadZipFile, NotImplementedError, RuntimeError, EOFError, OSError, zlib.error):
        raise problem from None


def read_calendar(content, file_name=""):
    """Returns the FoundCalendar in the bytes of an .ics file. Raises NotACalendar.

    One without a name of its own gets that of the file."""
    file = split_file(content.decode("utf-8-sig", errors="replace"))
    found = first_by_name(read_lines(file.lines))
    name = _first_text(found, ("X-WR-CALNAME", "NAME")) or _name_of_file(file_name)
    time_zone = find_by_name(_first_text(found, ("X-WR-TIMEZONE",)))
    colour = _first_text(found, ("COLOR", "X-APPLE-CALENDAR-COLOR", "X-OUTLOOK-COLOR"))
    return FoundCalendar(
        name=name[:200],
        description=_first_text(found, ("X-WR-CALDESC", "DESCRIPTION"))[:8000],
        time_zone=time_zone,
        colour=read_own_colour(found) or read_colour(colour),
        groups=group_by_uid(file.events),
        zone_blocks=file.time_zones)


def _first_text(found, names):
    """Returns the text of the first of some properties that is there."""
    for name in names:
        if name in found:
            text = read_text(found[name].value).strip()
            if text:
                return text
    return ""


def _name_of_file(file_name):
    """Makes "Takeout/Calendar/Work.ics" into "Work"."""
    name = file_name.replace("\\", "/").rpartition("/")[2]
    if name.lower().endswith(CALENDAR_ENDING):
        name = name[:-len(CALENDAR_ENDING)]
    return name.strip() or "Imported"


def group_by_uid(event_blocks):
    """Returns lists of the events with the same UID: a series and its changed
    occurrences. An event without a UID is alone."""
    groups = {}
    for block in event_blocks:
        uid = find_uid(block) or f"without a UID {len(groups)}"
        groups.setdefault(uid, []).append(block)
    whole_groups = []
    for blocks in groups.values():
        whole_groups += _split_without_series(blocks)
    return whole_groups


def _split_without_series(blocks):
    """Returns the lists that the events with one UID make.

    Someone who was invited to some occurrences only has these without their
    series. Each is an event by itself then."""
    occurrences = {}
    for block in blocks:
        line = _find_occurrence_line(block)
        if line is None:
            return [blocks]
        occurrences.setdefault(line, []).append(block)
    return list(occurrences.values())


def _find_occurrence_line(block):
    """Returns the line that says which occurrence of a series this is, or None."""
    for line in block:
        if line.upper().startswith("RECURRENCE-ID"):
            return line
    return None


def find_uid(block):
    """Returns the UID of an event, or None. Its other lines are not read."""
    for line in block:
        if line[:4].upper() in ("UID:", "UID;"):
            uid = first_by_name(read_lines([line])).get("UID")
            return read_text(uid.value).strip() if uid else None
    return None
