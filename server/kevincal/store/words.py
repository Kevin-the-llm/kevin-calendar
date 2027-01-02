"""Splits text into words that can be compared, for the search."""

import re
import unicodedata

# Without the underscore, which marks italic words in a description.
WORD = re.compile(r"[^\W_]+")

# Scripts that are written without spaces between words: Thai, Lao, Myanmar,
# Khmer, Japanese and Chinese. Each character counts as a word there.
UNSPACED_CHARACTER = re.compile(
    "([\u0e00-\u0eff\u1000-\u109f\u1780-\u17ff\u3040-\u30ff\u31f0-\u31ff"
    "\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\uff66-\uff9f\U00020000-\U0003134f])")

# What is longer is part of a link or a file, not a word.
LONGEST_WORD = 60


def list_words(text):
    """Returns the words of a text, without capitals and accents."""
    words = []
    for match in WORD.finditer(text):
        for piece in UNSPACED_CHARACTER.split(match.group()):
            word = _simplify(piece)
            if 0 < len(word) <= LONGEST_WORD:
                words.append(word)
    return words


def _simplify(word):
    """Makes "Café" and "cafe" the same."""
    letters = []
    for character in unicodedata.normalize("NFKD", word.casefold()):
        if not unicodedata.combining(character):
            letters.append(character)
    return "".join(letters)


def has_all_words(text, query_words):
    """Returns whether each query word is in a text, or begins a word in it."""
    words = list_words(text)
    for query_word in query_words:
        if not any(word.startswith(query_word) for word in words):
            return False
    return True
