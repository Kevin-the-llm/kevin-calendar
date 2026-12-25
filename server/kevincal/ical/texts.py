"""The words in an iCalendar file: escaping, and descriptions in HTML."""

import html.parser
import re

# Google writes descriptions in HTML, others in plain text with a stray "<".
HTML_TAG = re.compile(r"</?(a|b|i|u|p|br|em|strong|span|div|ul|ol|li|html|body|font|h[1-6])\b[^<>]*>", re.IGNORECASE)

# A link without one of these could run a script when it is clicked.
SAFE_LINK = re.compile(r"(https?|mailto|tel):", re.IGNORECASE)

ESCAPED = re.compile(r"\\(.)", re.DOTALL)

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


def to_plain_text(text):
    """Turns HTML into plain text and keeps its links. Other text stays as it is."""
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

    def handle_starttag(self, tag, attrs):
        if tag == "li":
            self._end_line()
            self.pieces.append("- ")
        elif tag == "br":
            self.pieces.append("\n")
        elif tag in LINE_TAGS:
            self._end_line()
        elif tag == "a":
            self.link = dict(attrs).get("href")
            self.link_start = len(self.pieces)

    def handle_endtag(self, tag):
        if tag in LINE_TAGS and tag != "br":
            self._end_line()
        elif tag == "a" and self.link is not None:
            words = "".join(self.pieces[self.link_start:]).strip()
            if SAFE_LINK.match(self.link) and self.link.removeprefix("mailto:") != words:
                self.pieces.append(f" ({self.link})" if words else self.link)
            self.link = None

    def handle_data(self, data):
        self.pieces.append(data)

    def _end_line(self):
        """Starts a new line, unless the last one is empty."""
        if self.pieces and not self.pieces[-1].endswith("\n"):
            self.pieces.append("\n")

    def text(self):
        """Returns what was collected, without a pile of empty lines."""
        return re.sub(r"\n{3,}", "\n\n", "".join(self.pieces)).strip()
