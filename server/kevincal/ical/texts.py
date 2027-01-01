"""The words in an iCalendar file: escaping, and descriptions in HTML."""

import html.parser
import re

# Google writes descriptions in HTML, others in plain text with a stray "<".
HTML_TAG = re.compile(r"</?(a|b|i|u|p|br|em|strong|span|div|ul|ol|li|html|body|font|h[1-6])\b[^<>]*>", re.IGNORECASE)

# A link without one of these could run a script when it is clicked.
SAFE_LINK = re.compile(r"(https?|mailto|tel):", re.IGNORECASE)

ESCAPED = re.compile(r"\\(.)", re.DOTALL)

# The app's text_marks.dart reads these.
MARKS = {"b": "**", "strong": "**", "i": "_", "em": "_"}

# An address with brackets would end the app's mark for a link too early.
NAMED_LINK = re.compile(r"https?://[^\s<>\"()]+", re.IGNORECASE)

LINE_TAGS = {"br", "p", "div", "li", "ul", "ol", "h1", "h2", "h3", "h4", "h5", "h6"}


def read_text(value):
    """Undoes the escaping of a text."""
    text = ESCAPED.sub(lambda match: "\n" if match[1] in "nN" else match[1], value)
    return text.replace("\r\n", "\n").replace("\r", "\n")


def write_text(text):
    """Escapes a text for a file. The library's own way changes "C:\\New"."""
    for character in ("\\", ";", ","):
        text = text.replace(character, "\\" + character)
    return text.replace("\r\n", "\n").replace("\r", "\n").replace("\n", "\\n")


def to_marked_text(text):
    """Turns HTML into text with the app's marks for bold, italic, lists and links.

    Other text stays as it is.
    """
    if not HTML_TAG.search(text):
        return text
    reader = _HtmlReader()
    reader.feed(text)
    reader.close()
    return reader.text()


class _HtmlReader(html.parser.HTMLParser):
    """Collects the words of some HTML."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.pieces = []
        self.link = None
        self.link_start = 0
        self.mark_starts = []
        self.item_numbers = []

    def handle_starttag(self, tag, attrs):
        if tag == "li":
            self._end_line()
            self.pieces.append(self._next_item_mark())
        elif tag == "br":
            self.pieces.append("\n")
        elif tag in LINE_TAGS:
            self._end_line()
            if tag in ("ul", "ol"):
                self.item_numbers.append(1 if tag == "ol" else None)
        elif tag in MARKS:
            self.mark_starts.append((tag, len(self.pieces)))
        elif tag == "a":
            self.link = dict(attrs).get("href")
            self.link_start = len(self.pieces)

    def handle_endtag(self, tag):
        if tag in LINE_TAGS and tag != "br":
            self._end_line()
            if tag in ("ul", "ol") and self.item_numbers:
                self.item_numbers.pop()
        elif tag in MARKS and self.mark_starts and self.mark_starts[-1][0] == tag:
            _, start = self.mark_starts.pop()
            self._mark_words(start, MARKS[tag])
        elif tag == "a" and self.link is not None:
            self._end_link()
            self.link = None

    def _next_item_mark(self):
        """Returns what an item of the list starts with: a dash, or its number."""
        if not self.item_numbers or self.item_numbers[-1] is None:
            return "- "
        number = self.item_numbers[-1]
        self.item_numbers[-1] = number + 1
        return f"{number}. "

    def _mark_words(self, start, mark):
        """Puts a mark around the words since start, in each line by itself."""
        marked_lines = []
        for line in "".join(self.pieces[start:]).split("\n"):
            words = line.strip()
            marked_lines.append(line.replace(words, f"{mark}{words}{mark}") if words else line)
        self.pieces[start:] = ["\n".join(marked_lines)]

    def _end_link(self):
        """Adds the address of a link to its words."""
        words = "".join(self.pieces[self.link_start:]).strip()
        if not SAFE_LINK.match(self.link) or self.link.removeprefix("mailto:") == words:
            return
        if not words:
            self.pieces.append(self.link)
        elif NAMED_LINK.fullmatch(self.link) and not re.search(r"[\[\]\n]", words):
            self.pieces[self.link_start:] = [f"[{words}]({self.link})"]
        else:
            self.pieces.append(f" ({self.link})")

    def handle_data(self, data):
        self.pieces.append(data)

    def _end_line(self):
        """Starts a new line, unless the last one is empty."""
        if self.pieces and not self.pieces[-1].endswith("\n"):
            self.pieces.append("\n")

    def text(self):
        """Returns what was collected, without a pile of empty lines."""
        return re.sub(r"\n{3,}", "\n\n", "".join(self.pieces)).strip()
