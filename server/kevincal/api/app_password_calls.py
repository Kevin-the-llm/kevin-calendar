"""The calls about passwords for other calendar apps."""

from . import validate

PASSWORD_CHECKS = {"name": validate.filled_text_up_to(100)}


def get_app_passwords(request):
    """GET /v1/app-passwords"""
    return 200, {"app_passwords": request.services.app_passwords.list(request.person.id)}


def post_app_password(request):
    """POST /v1/app-passwords"""
    fields = validate.checked_fields(request.read_json(), PASSWORD_CHECKS, required=("name",))
    app_password, password = request.services.app_passwords.make(request.person.id, fields["name"])
    return 201, {"app_password": app_password, "password": password}


def delete_app_password(request):
    """DELETE /v1/app-passwords/{id}"""
    request.services.app_passwords.remove(request.person.id, request.path_values["id"])
    return 200, {"ok": True}


ROUTES = [
    ("GET", "/v1/app-passwords", get_app_passwords),
    ("POST", "/v1/app-passwords", post_app_password),
    ("DELETE", "/v1/app-passwords/{id}", delete_app_password),
]
