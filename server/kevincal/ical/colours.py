"""Turns the colours of files into the twelve of the app, and back."""

import re

# As the app draws them on its light theme.
APP_COLOURS = {
    "indigo": "3D4C9E",
    "teal": "17616B",
    "plum": "7A3E6E",
    "olive": "5B6B1F",
    "brown": "8A5A00",
    "red": "B3261E",
    "rust": "A8461F",
    "green": "2F6F44",
    "blue": "1F5F99",
    "violet": "6B479C",
    "rose": "A8385F",
    "grey": "5E5A57",
}

# A file names colours by the words of CSS. These have a word of their own, and
# come back as they were.
WORDS_IN_FILES = {**{name: name for name in APP_COLOURS}, "rust": "sienna", "rose": "palevioletred", "grey": "gray"}

# The other words of CSS that calendar apps use, with the closest colour.
NEAREST_TO_WORD = {
    "navy": "indigo", "slateblue": "indigo", "darkslateblue": "indigo", "midnightblue": "indigo",
    "turquoise": "teal", "aqua": "teal", "cyan": "teal", "darkcyan": "teal", "cadetblue": "teal",
    "mediumturquoise": "teal", "lightseagreen": "teal",
    "purple": "plum", "magenta": "plum", "fuchsia": "plum", "orchid": "plum", "darkmagenta": "plum",
    "darkolivegreen": "olive", "olivedrab": "olive", "yellowgreen": "olive", "darkkhaki": "olive",
    "gold": "brown", "goldenrod": "brown", "darkgoldenrod": "brown", "yellow": "brown", "peru": "brown",
    "saddlebrown": "brown", "tan": "brown",
    "crimson": "red", "firebrick": "red", "darkred": "red", "maroon": "red", "indianred": "red",
    "orange": "rust", "darkorange": "rust", "orangered": "rust", "tomato": "rust", "coral": "rust",
    "salmon": "rust", "chocolate": "rust",
    "lime": "green", "limegreen": "green", "seagreen": "green", "darkgreen": "green",
    "forestgreen": "green", "mediumseagreen": "green", "lightgreen": "green",
    "royalblue": "blue", "steelblue": "blue", "dodgerblue": "blue", "skyblue": "blue",
    "deepskyblue": "blue", "cornflowerblue": "blue", "lightblue": "blue", "darkblue": "blue",
    "blueviolet": "violet", "darkviolet": "violet", "mediumpurple": "violet", "darkorchid": "violet",
    "lavender": "violet", "rebeccapurple": "violet",
    "pink": "rose", "hotpink": "rose", "deeppink": "rose", "lightpink": "rose", "mediumvioletred": "rose",
    "black": "grey", "silver": "grey", "slategray": "grey", "dimgray": "grey", "darkgray": "grey",
    "lightgray": "grey", "slategrey": "grey", "dimgrey": "grey", "darkgrey": "grey", "lightgrey": "grey",
}

# A file can only name colours. This line of our own files has the exact one.
OWN_COLOUR_PROPERTY = "X-KEVIN-COLOUR"
OWN_COLOUR = re.compile("#[0-9A-F]{6}")

HEX_COLOUR = re.compile("#([0-9A-F]{6})([0-9A-F]{2})?", re.IGNORECASE)


def read_colour(value):
    """Returns the app's colour for a word or a value like #FF2968. None when it
    is neither."""
    word = value.strip().lower()
    for name, word_in_files in WORDS_IN_FILES.items():
        if word in (name, word_in_files):
            return name
    hex_colour = HEX_COLOUR.fullmatch(word)
    if hex_colour:
        return _find_nearest(_read_hex(hex_colour.group(1)))
    return NEAREST_TO_WORD.get(word)


def read_own_colour(found):
    """Returns the colour that a person mixed, from the first Line of each name.
    None when there is none."""
    line = found.get(OWN_COLOUR_PROPERTY)
    if line is None or not OWN_COLOUR.fullmatch(line.value):
        return None
    # Another app that changes the colour keeps this line of ours as it was.
    if "COLOR" in found and read_colour(found["COLOR"].value) != read_colour(line.value):
        return None
    return line.value


def write_colour(colour):
    """Returns the lines for a colour of the app, or for one that a person mixed."""
    if colour in WORDS_IN_FILES:
        return [f"COLOR:{WORDS_IN_FILES[colour]}"]
    return [f"COLOR:{WORDS_IN_FILES[read_colour(colour)]}", f"{OWN_COLOUR_PROPERTY}:{colour}"]


def write_hex(colour):
    """Returns a colour of the app, or one that a person mixed, like #FF2968."""
    if colour in APP_COLOURS:
        return f"#{APP_COLOURS[colour]}"
    return colour


def _find_nearest(wanted):
    """Returns the name of the colour with the most similar red, green and blue."""
    def distance(name):
        colour = _read_hex(APP_COLOURS[name])
        return sum((ours - theirs) ** 2 for ours, theirs in zip(colour, wanted, strict=True))
    return min(APP_COLOURS, key=distance)


def _read_hex(text):
    """Returns the red, green and blue of a colour like FF2968."""
    return bytes.fromhex(text)
