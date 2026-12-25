"""The calls about time zones."""

import datetime

from ..times import known_time_zones, list_offsets, offset_minutes
from . import validate

LONGEST_RANGE_IN_DAYS = 20 * 366


def get_zones(request):
    """GET /v1/zones?day="""
    day = validate.query_value(request.query, "day", validate.day)
    noon = datetime.datetime.fromisoformat(f"{day}T12:00:00+00:00")
    zones = []
    for name in sorted(known_time_zones()):
        zones.append({"name": name, "offset_minutes": offset_minutes(noon, name)})
    return 200, {"zones": zones}


def get_zone_offsets(request):
    """GET /v1/zone-offsets?zone=&from=&to="""
    time_zone = validate.query_value(request.query, "zone", validate.time_zone)
    first_day, day_after = validate.day_range(request.query, LONGEST_RANGE_IN_DAYS)
    offsets = list_offsets(time_zone, first_day, day_after)
    return 200, {"time_zone": time_zone, "offsets": offsets}


ROUTES = [
    ("GET", "/v1/zones", get_zones),
    ("GET", "/v1/zone-offsets", get_zone_offsets),
]
