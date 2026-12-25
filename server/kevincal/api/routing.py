"""Finds the call for a method and path."""

import dataclasses
import re
import urllib.parse
from collections.abc import Callable


@dataclasses.dataclass(frozen=True)
class Route:
    """One call: its path template and the function that answers it."""

    method: str
    template: str
    pattern: re.Pattern
    answer: Callable


def compile_routes(routes):
    """Turns (method, template, function) rows into Routes."""
    compiled_routes = []
    for method, template, answer in routes:
        # "/v1/events/{id}" becomes "/v1/events/(?P<id>[^/]+)".
        pattern = re.compile(re.sub(r"\{(\w+)\}", r"(?P<\1>[^/]+)", template))
        compiled_routes.append(Route(method, template, pattern, answer))
    return compiled_routes


def find_route(routes, method, path):
    """Returns (route, path values, allowed methods).

    The route is None when nothing matches. The allowed methods are then those
    that the path does have."""
    allowed_methods = []
    for route in routes:
        match = route.pattern.fullmatch(path)
        if match is None:
            continue
        if route.method == method:
            path_values = {}
            for name, value in match.groupdict().items():
                path_values[name] = urllib.parse.unquote(value)
            return route, path_values, []
        allowed_methods.append(route.method)
    return None, {}, allowed_methods
