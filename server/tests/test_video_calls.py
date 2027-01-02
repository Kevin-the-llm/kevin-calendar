"""The link of a video call: typed, imported and exported."""

import unittest

from import_for_tests import ImportTestCase, make_file

from kevincal.video import read_call_site

LINK = "https://meet.example.com/team,1;a"
TALK = """BEGIN:VEVENT
UID:talk
DTSTART:20270503T100000Z
DTEND:20270503T110000Z
SUMMARY:Talk
{}
END:VEVENT"""


class VideoCallTest(ImportTestCase):
    def export_lines(self):
        return self.export().replace(b"\r\n ", b"").decode()

    def import_talk(self, lines):
        self.import_file(make_file(TALK.format(lines)))
        return self.get_by_title("Talk")

    def test_an_event_keeps_its_link_and_can_lose_it(self):
        event = self.make_event(video_link=LINK)
        self.assertEqual(event["video_link"], LINK)
        changed = self.call_ok(
            "PATCH", f"/v1/events/{event['id']}", {"base_revision": 1, "video_link": ""}, schema="Event")
        self.assertEqual(changed["video_link"], "")

    def test_only_https_is_a_link(self):
        event = self.make_event()
        for link in ("http://a.example", "javascript:run()", "https://a b", "https://a\nX:1",
                     "https://" + "a" * 2000, None):
            with self.subTest(link=link):
                status, _answer = self.service.call(
                    "PATCH", f"/v1/events/{event['id']}", {"base_revision": 1, "video_link": link})
                self.assertEqual(status, 400)

    def test_an_exported_link_comes_back_the_same(self):
        self.make_event(title="Talk", video_link=LINK)
        exported = self.export_lines()
        self.assertIn(f"CONFERENCE;VALUE=URI;FEATURE=VIDEO:{LINK}\r\n", exported)
        report = self.import_file(exported.encode())
        self.assertEqual(report["unchanged"], 1)

    def test_a_phone_number_for_the_call_is_kept_for_the_export(self):
        event = self.import_talk(
            "CONFERENCE;VALUE=URI;FEATURE=PHONE:tel:+1-555-0100\n"
            "CONFERENCE;VALUE=URI;FEATURE=VIDEO:https://meet.example.com/a")
        self.assertEqual(event["video_link"], "https://meet.example.com/a")
        exported = self.export_lines()
        self.assertEqual(exported.count("tel:+1-555-0100"), 1)
        self.assertEqual(exported.count("https://meet.example.com/a"), 2)

    def test_a_call_site_needs_a_plain_https_address(self):
        self.assertIsNone(read_call_site(""))
        self.assertEqual(read_call_site("https://meet.example.com"), "https://meet.example.com/")
        for address in ("http://meet.example.com", "https://meet.example.com/?room="):
            with self.subTest(address=address), self.assertRaises(SystemExit):
                read_call_site(address)


if __name__ == "__main__":
    unittest.main()
