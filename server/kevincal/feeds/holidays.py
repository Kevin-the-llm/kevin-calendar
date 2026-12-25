"""The public holidays of a country, as a calendar file.

They are worked out here, so that no one else hears which country it is, and the
list never runs out.
"""

import dataclasses
import datetime
import functools
import re
import unicodedata

import holidays
from holidays.registry import COUNTRIES
from icalendar.parser import Contentline

from ..ical.texts import write_text
from .languages import name_language

YEARS_BACK = 1
YEARS_AHEAD = 3
ENGLISH = "en_US"

# The library writes names as "AntiguaAndBarbuda".
WHERE_A_WORD_STARTS = re.compile(r"(?<=[a-z])(?=[A-Z])")
SMALL_WORDS = {"And": "and", "Of": "of", "The": "the"}
OTHER_COUNTRY_NAMES = {
    "Aland Islands": "Åland Islands",
    "Curacao": "Curaçao",
    "DRCongo": "DR Congo",
    "Guinea Bissau": "Guinea-Bissau",
    "Reunion": "Réunion",
    "Saint Barthelemy": "Saint Barthélemy",
    "Sao Tome and Principe": "São Tomé and Príncipe",
    "Syrian Arab Republic": "Syria",
    "Timor Leste": "Timor-Leste",
}

# Shorter ones are codes, like "GP" for Guadeloupe.
SHORTEST_REGION_NAME = 4


class UnknownHolidays(ValueError):
    """There is no such country, region or language. The text says which."""


@dataclasses.dataclass(frozen=True)
class HolidayChoice:
    """Whose holidays, and in which language. None is the country's own."""

    country: str
    region: str | None = None
    language: str | None = None


@functools.lru_cache(maxsize=1)
def list_countries(year):
    """Returns the countries of the API's HolidayCountries, with what they offer
    in a year."""
    countries = []
    for class_name, code, *_aliases in COUNTRIES.values():
        country = holidays.country_holidays(code, years=year)
        regions = _list_regions(code, country, year)
        if country or regions:
            countries.append({
                "code": code,
                "name": _name_country(class_name),
                "languages": _list_languages(country),
                "regions": regions,
            })
    countries.sort(key=_sort_key)
    return countries


def _sort_key(entry):
    """Puts Åland near Albania and not after Zimbabwe."""
    plain_name = unicodedata.normalize("NFKD", entry["name"]).encode("ascii", "ignore")
    return plain_name.lower()


def _name_country(class_name):
    """Makes "AntiguaAndBarbuda" into "Antigua and Barbuda"."""
    words = [SMALL_WORDS.get(word, word) for word in WHERE_A_WORD_STARTS.split(class_name)]
    name = " ".join(words)
    return OTHER_COUNTRY_NAMES.get(name, name)


def _list_languages(country):
    """Returns the languages of a country's holidays, its own first, then English."""
    if country.default_language is None:
        return []
    codes = [country.default_language, ENGLISH, *country.supported_languages]
    names = {}
    for code in codes:
        # British and American English would be two rows that look the same.
        if code in country.supported_languages and name_language(code) not in names:
            names[name_language(code)] = code
    if len(names) == 1:
        return []
    return [{"code": code, "name": name} for name, code in names.items()]


def _list_regions(country_code, country, year):
    """Returns the regions that have other holidays than the whole country."""
    regions = []
    for code in country.subdivisions:
        if holidays.country_holidays(country_code, subdiv=code, years=year) != country:
            regions.append({"code": code, "name": _name_region(country, code)})
    regions.sort(key=_sort_key)
    return regions


def _name_region(country, region_code):
    """Returns the first full name of a region, or its code."""
    for name, code in country.subdivisions_aliases.items():
        if code == region_code and len(name) >= SHORTEST_REGION_NAME:
            return name
    return region_code


def check_choice(choice, year):
    """Raises UnknownHolidays unless list_countries() offers this."""
    country = _find(list_countries(year), choice.country)
    if country is None:
        raise UnknownHolidays("The holidays of this country are not known.")
    if choice.region is not None and _find(country["regions"], choice.region) is None:
        raise UnknownHolidays("The holidays of this region are not known.")
    if choice.language is not None and _find(country["languages"], choice.language) is None:
        raise UnknownHolidays("The holidays are not known in this language.")


def name_choice(choice, year):
    """Returns "France", or "France, Alsace"."""
    country = _find(list_countries(year), choice.country)
    if choice.region is None:
        return country["name"]
    return f"{country['name']}, {_find(country['regions'], choice.region)['name']}"


def _find(entries, code):
    """Returns the entry with this code, or None."""
    for entry in entries:
        if entry["code"] == code:
            return entry
    return None


def write_holidays(choice, today):
    """Returns the bytes of a file with the holidays around today."""
    years = range(today.year - YEARS_BACK, today.year + YEARS_AHEAD + 1)
    days = holidays.country_holidays(
        choice.country, subdiv=choice.region, language=choice.language, years=years)
    lines = ["BEGIN:VCALENDAR", "VERSION:2.0"]
    for day in sorted(days):
        for number, name in enumerate(days.get_list(day)):
            lines += _write_day(choice.country, day, number, name)
    lines.append("END:VCALENDAR")
    return b"".join(Contentline(line).to_ical() + b"\r\n" for line in lines)


def _write_day(country_code, day, number, name):
    """Returns the lines of one holiday. It doesn't make anyone busy."""
    day_after = day + datetime.timedelta(days=1)
    return [
        "BEGIN:VEVENT",
        f"UID:{day.isoformat()}-{number}@{country_code.lower()}.holidays",
        f"DTSTART;VALUE=DATE:{day:%Y%m%d}",
        f"DTEND;VALUE=DATE:{day_after:%Y%m%d}",
        f"SUMMARY:{write_text(name)}",
        "TRANSP:TRANSPARENT",
        "END:VEVENT",
    ]
