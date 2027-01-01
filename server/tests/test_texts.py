"""The descriptions that Google and others write in HTML."""

import unittest

from kevincal.ical.texts import to_marked_text


class MarkedTextTest(unittest.TestCase):
    def test_bold_italic_and_lists_get_the_marks_of_the_app(self):
        for html, marked in (
            ("Bring <b>the plans </b>and <i>a pen</i>", "Bring **the plans** and _a pen_"),
            ("<strong><em>Now</em></strong>", "**_Now_**"),
            ("<b>One<br>Two</b>", "**One**\n**Two**"),
            ("<ul><li>Milk</li><li><b>Eggs</b></li></ul>", "- Milk\n- **Eggs**"),
            ("<ol><li>Mix</li><li>Bake</li></ol>", "1. Mix\n2. Bake"),
            ("An <b></b>empty one<br>", "An empty one"),
        ):
            with self.subTest(html=html):
                self.assertEqual(to_marked_text(html), marked)

    def test_a_link_keeps_its_words_and_its_address(self):
        for html, marked in (
            ('<a href="https://a.example/x">the map</a>', "[the map](https://a.example/x)"),
            ('<a href="https://a.example/x">https://a.example/x</a>', "https://a.example/x"),
            ('<a href="https://a.example/(x)">map</a>', "map (https://a.example/(x))"),
            ('<a href="mailto:sam@a.example">Sam</a>', "Sam (mailto:sam@a.example)"),
            ('<a href="javascript:run()">map</a>', "map"),
        ):
            with self.subTest(html=html):
                self.assertEqual(to_marked_text(html), marked)

    def test_tags_that_are_mixed_up_lose_no_words(self):
        self.assertEqual(to_marked_text("<b>One <i>two</b> three</i> four"), "One _two three_ four")

    def test_text_without_html_stays_as_it_is(self):
        self.assertEqual(to_marked_text("2 < 3 and snake_case_name"), "2 < 3 and snake_case_name")


if __name__ == "__main__":
    unittest.main()
