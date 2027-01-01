"""The calls about deleted events. Restoring one is in event_calls.py."""

from . import validate


def get_trash(request):
    """GET /v1/trash"""
    return 200, {"items": request.services.trash.list(request.person.id)}


def delete_trash(request):
    """DELETE /v1/trash"""
    request.services.trash.empty(request.person.id)
    return 200, {"ok": True}


def delete_trash_item(request):
    """DELETE /v1/trash/{id}?at="""
    _scope, recurrence_id = validate.occurrence_query(request.query)
    request.services.trash.remove(request.person.id, request.path_values["id"], recurrence_id)
    return 200, {"ok": True}


ROUTES = [
    ("GET", "/v1/trash", get_trash),
    ("DELETE", "/v1/trash", delete_trash),
    ("DELETE", "/v1/trash/{id}", delete_trash_item),
]
