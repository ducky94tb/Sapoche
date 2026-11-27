"""Tests of the signed-in scrubber. Run: python3 -I app/tool/test_tv_scrub.py"""
import json
import os
import re
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tv_signin_fixture as t  # noqa: E402

REAL = {
    "title": "My Private Shelf Title",
    "card": "Secret Video Name",
    "chan": "UCabcdefghijklmnopqrstuv",
    "vid": "dQw4w9WgXcQ",
    "vid2": "aBcDeFgHiJk",
    "pl": "PLabcdefghijklmnopqrstuvwxyz012345",
    "avatar": "https://yt3.ggpht.com/ytc/AIdro_secretavatar=s88",
    "email": "owner.person@example.com",
    "ya29": "ya29.A0SecretAccessTokenValue",
    "ip": "https://rr1.googlevideo.com/videoplayback?ip=203.0.113.9&id=x",
    "ipquery": "https://example.org/x?ip=203.0.113.9",
    "cont": "EpsDEgZSZWFsU2VjcmV0Q29udGludWF0aW9u",
}


def synthetic():
    r = REAL
    return {
        "responseContext": {"visitorData": "abc"},
        "frameworkUpdates": {"x": 1},
        "contents": {"tvBrowseRenderer": {"content": {"tvSurfaceContentRenderer": {"content": {"sectionListRenderer": {
            "contents": [
                {"shelfRenderer": {
                    "trackingParams": "zzz",
                    "title": {"simpleText": r["title"]},
                    "style": "TV_SHELF_STYLE_X",
                    "content": {"horizontalListRenderer": {"items": [
                        {"lockupViewModel": {
                            "contentId": r["vid"],
                            "contentType": "LOCKUP_CONTENT_TYPE_VIDEO",
                            "metadata": {"lockupMetadataViewModel": {"title": {"content": r["card"]}}},
                            "image": {"sources": [{"url": r["avatar"]}]},
                            "rendererContext": {"commandContext": {"onTap": {"innerTubeCommand": {
                                "watchEndpoint": {"videoId": r["vid"], "playlistId": r["pl"]},
                                "browseEndpoint": {"browseId": r["chan"]}}}}},
                        }},
                        {"tileRenderer": {
                            "style": "TILE_STYLE_YTLR_DEFAULT",
                            "contentType": "TILE_CONTENT_TYPE_VIDEO",
                            "contentId": r["vid2"],
                            "metadata": {"tileMetadataRenderer": {
                                "title": {"simpleText": r["card"]},
                                "lines": [{"lineRenderer": {"items": [{"lineItemRenderer": {"text": {"runs": [{"text": r["email"]}]}}}]}}]}},
                            "header": {"tileHeaderRenderer": {"thumbnail": {"thumbnails": [{"url": r["avatar"]}]},
                                "badges": [{"thumbnailOverlayTimeStatusRenderer": {"style": "DEFAULT", "text": {"simpleText": "3:21"}}}]}},
                            "onSelectCommand": {"watchEndpoint": {"videoId": r["vid2"]}},
                            "accessibility": {"accessibilityData": {"label": r["card"]}},
                        }},
                    ]}},
                }},
                {"continuationItemRenderer": {"continuationEndpoint": {"continuationCommand": {"token": r["cont"]}}}},
                {"debug": {"a": r["ya29"], "b": r["ip"], "c": r["ipquery"]}},
            ]}}}}}},
    }


class ScrubTest(unittest.TestCase):
    def setUp(self):
        self.out = t.scrub(synthetic())
        self.text = json.dumps(self.out)

    def test_no_original_survives(self):
        for name, value in REAL.items():
            self.assertNotIn(value, self.text, name)
        for bad in ("googlevideo", "ya29.", "203.0.113.9", "@", '"1//'):
            self.assertNotIn(bad, self.text, bad)

    def test_structure_survives(self):
        for key in ("shelfRenderer", "lockupViewModel", "tileRenderer", "horizontalListRenderer",
                    "tileMetadataRenderer", "thumbnailOverlayTimeStatusRenderer", "continuationCommand",
                    "watchEndpoint", "contentType", "style"):
            self.assertIn('"%s"' % key, self.text, key)
        for value in ("LOCKUP_CONTENT_TYPE_VIDEO", "TILE_CONTENT_TYPE_VIDEO", "TV_SHELF_STYLE_X",
                      "TILE_STYLE_YTLR_DEFAULT", '"style": "DEFAULT"'):
            self.assertIn(value, self.text, value)
        cmd = self.out["contents"]["tvBrowseRenderer"]["content"]["tvSurfaceContentRenderer"]["content"][
            "sectionListRenderer"]["contents"][1]["continuationItemRenderer"]["continuationEndpoint"]["continuationCommand"]
        self.assertTrue(cmd["token"])

    def test_dropped_keys(self):
        for key in ("responseContext", "frameworkUpdates", "trackingParams", "visitorData"):
            self.assertNotIn(key, self.text)

    def test_placeholders(self):
        self.assertRegex(self.text, r'"Text \d+"')
        self.assertRegex(self.text, r'"v\d{10}"')
        self.assertRegex(self.text, r'"PL\d{10}"')
        self.assertRegex(self.text, r'"UC\d{22}"')
        self.assertRegex(self.text, r'"https://example\.invalid/\d+"')

    def test_stable_within_a_run(self):
        a = t.Scrubber().scrub({"x": [{"videoId": "dQw4w9WgXcQ"}, {"contentId": "dQw4w9WgXcQ"}, {"videoId": "aBcDeFgHiJk"}]})
        v = [a["x"][0]["videoId"], a["x"][1]["contentId"], a["x"][2]["videoId"]]
        self.assertEqual(v[0], v[1])
        self.assertNotEqual(v[0], v[2])
        b = t.Scrubber().scrub({"a": {"text": "same"}, "b": {"simpleText": "same"}, "c": {"label": "other"}})
        self.assertEqual(b["a"]["text"], b["b"]["simpleText"])
        self.assertNotEqual(b["a"]["text"], b["c"]["label"])

    def test_no_id_shaped_value_left(self):
        for s in re.findall(r'": "([^"]*)"', self.text):
            if t.id_shaped(s):
                self.assertRegex(s, r"^v\d{10}$")

    def test_page_ids_and_enums_kept(self):
        o = t.scrub({"browseId": "FEsubscriptions", "style": "ALIGN_START", "x": {"browseId": "VL" + REAL["pl"]}})
        self.assertEqual(o["browseId"], "FEsubscriptions")
        self.assertEqual(o["style"], "ALIGN_START")
        self.assertRegex(o["x"]["browseId"], r"^VLPL\d{10}$")

    def test_first_playlist_id(self):
        self.assertEqual(t.first_playlist_id(synthetic()), REAL["pl"])
        self.assertEqual(t.first_playlist_id({"a": {"browseId": "VLPLxyz123"}}), "PLxyz123")
        self.assertIsNone(t.first_playlist_id({"a": 1}))


if __name__ == "__main__":
    unittest.main()
