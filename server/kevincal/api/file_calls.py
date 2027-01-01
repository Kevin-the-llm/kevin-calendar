"""The calls that take and give files: calendars, and what is attached to events."""

import base64
import binascii
import dataclasses
import io
import re
import zipfile

from ..ical.files import UnreadableFile, open_file
from ..store.files import NoRoomForFile
from . import validate
from .errors import ApiError, bad_request
from .file_answer import CALENDAR_TYPE, FileAnswer

MOST_FILE_BYTES = 10 * 1024 * 1024

# Base64 makes a file a third larger.
MOST_BODY_BYTES = 14 * 1024 * 1024

# These mean something in the name of a file.
UNSAFE_IN_NAMES = re.compile(r'[\x00-\x1f/\\:*?"<>|]')


def post_import(request):
    """POST /v1/import?dry_run="""
    body = validate.json_object(request.read_json(MOST_BODY_BYTES))
    file_name = validate.text_up_to(200)("file_name", body.get("file_name", ""))
    try:
        found_calendars = open_file(_read_file(body.get("file")), file_name)
    except UnreadableFile as problem:
        raise bad_request(str(problem)) from None
    if request.query.get("dry_run") == ["1"]:
        return 200, {"calendars": [_describe(found_calendar) for found_calendar in found_calendars]}
    targets = _read_targets(body.get("targets"), found_calendars)
    start_at = validate.number_between(0, 10_000_000)("start_at", body.get("start_at", 0))
    report = request.services.importer.run(request.person.id, targets, start_at)
    return 200, dataclasses.asdict(report)


def _read_file(encoded_file):
    """Returns the bytes of the file in a request."""
    try:
        content = base64.b64decode(encoded_file, validate=True)
    except (TypeError, ValueError, binascii.Error):
        raise bad_request("file must be in base64") from None
    if len(content) > MOST_FILE_BYTES:
        raise ApiError(413, "This file is larger than 10 MB.")
    return content


def _describe(found_calendar):
    """Returns a calendar of the file as in the ImportPreview."""
    return {
        "name": found_calendar.name,
        "description": found_calendar.description,
        "time_zone": found_calendar.time_zone,
        "colour": found_calendar.colour,
        "event_count": len(found_calendar.groups),
    }


def _read_targets(targets, found_calendars):
    """Returns (calendar of the file, calendar id) for each target."""
    if not isinstance(targets, list) or len(targets) > len(found_calendars):
        raise bad_request("targets must be a list with one for each calendar")
    checks = {
        "index": validate.number_between(0, len(found_calendars) - 1),
        "calendar_id": validate.filled_text_up_to(100),
    }
    chosen = []
    for target in targets:
        fields = validate.checked_fields(target, checks, required=("index", "calendar_id"))
        chosen.append((found_calendars[fields["index"]], fields["calendar_id"]))
    return chosen


def get_export(request):
    """GET /v1/calendars/{id}/export.ics"""
    calendar, content = request.services.exporter.write(request.person.id, request.path_values["id"])
    return 200, FileAnswer(content, CALENDAR_TYPE, f"{_safe_name(calendar.name)}.ics")


def get_export_of_all(request):
    """GET /v1/export.zip"""
    time_zone = request.services.people.settings(request.person.id).time_zone
    packed = io.BytesIO()
    with zipfile.ZipFile(packed, "w", zipfile.ZIP_DEFLATED) as archive:
        for calendar, content in request.services.exporter.write_owned(request.person.id, time_zone):
            # Like Google, with the id, because two calendars can have one name.
            archive.writestr(f"{_safe_name(calendar.name)}_{calendar.id}.ics", content)
    return 200, FileAnswer(packed.getvalue(), "application/zip", "Kevin calendars.zip")


def post_file(request):
    """POST /v1/files"""
    body = validate.json_object(request.read_json(MOST_BODY_BYTES))
    content = _read_file(body.get("file"))
    try:
        file_id = request.services.files.add(request.person.id, content)
    except NoRoomForFile:
        raise ApiError(413, "Your files take all the space that there is. Delete some first.") from None
    return 201, {"id": file_id, "size": len(content)}


def get_file(request):
    """GET /v1/files/{id}"""
    content = request.services.files.read(request.person.id, request.path_values["id"])
    # Never as what it is: a browser must save it, and not run a page in it.
    return 200, FileAnswer(content, "application/octet-stream", "file")


def _safe_name(name):
    """Returns a calendar's name as the name of a file."""
    return UNSAFE_IN_NAMES.sub("_", name).strip(". ") or "Calendar"


ROUTES = [
    ("POST", "/v1/import", post_import),
    ("POST", "/v1/files", post_file),
    ("GET", "/v1/files/{id}", get_file),
    ("GET", "/v1/export.zip", get_export_of_all),
    ("GET", "/v1/calendars/{id}/export.ics", get_export),
]
