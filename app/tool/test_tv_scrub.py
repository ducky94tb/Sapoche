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

    def test_unknown_keys_and_shapes_do_not_survive(self):
        secrets = [
            "Owner Real Name", "Because you watched Secret Song", "Go to channel Owner Name",
            "owner at gmail dot com", "@ownerzqx", "ownerzqx", "/@ownerzqx",
            "yt3.ggpht.com/ytc/AIdro_secret=s88", "UCabcdefghijklmnopqrstuv",
            "PLabcdefghijklmnopqrstuvwxyz012345", "OLAK5uy_secretalbumlist", "RDdQw4w9WgXcQ",
            "watch-later-dQw4w9WgXcQ", "/vi/dQw4w9WgXcQ/hq.jpg", "/watch?v=dQw4w9WgXcQ",
            "Secret Title 1", "Secret Title 2", "abc_def_ghi", "Secret query words",
            "Q2xpY2tTZWNyZXRTZXJpYWxpemVkRW50aXR5S2V5", "zq9SecretValueXY123456",
            "secret hover words", "secret blurb words",
        ]
        s = secrets
        answer = {
            "headline": s[0], "subtitle": s[1], "tooltip": s[21], "accessibilityText": s[0],
            "a11yLabel": s[2], "description": s[22], "userName": s[0], "displayName": s[0],
            "placeholder": s[0], "hint": s[1], "message": s[1], "body": s[1], "header_text": s[0],
            "query": s[18], "metadataParts": [{"text2": s[1]}],
            "weirdKey": {"zzz": s[0], "yyy": [s[15], s[16]]},
            "email": s[3], "handle": s[4], "channelHandle": s[4], "handleNoAt": s[5],
            "canonicalBaseUrl": s[6], "avatarUrl": s[7], "id": s[8], "browseIdOther": s[8],
            "playlistIdList": [s[9]], "plid": s[9], "musicPl": s[10], "rdPl": s[11],
            "targetId": s[12], "thumbnailUrl": s[13], "navigationUrl": s[14],
            "entityKey": s[19], "serializedShareEntity": s[19], "feedbackToken": s[20],
            "undoToken": s[20], "params": s[19], "continuation": s[19], "shortId": s[17],
            "dQw4w9WgXcQ": {"Owner Real Name": 2, "Because you watched Secret Song": [s[15]]},
        }
        scrubbed = t.scrub(answer)
        out = json.dumps(scrubbed)
        values = []  # the output's strings: values, and keys other than the field names we wrote
        def walk(o):
            if isinstance(o, dict):
                for k, v in o.items():
                    if k not in answer and k not in answer["weirdKey"]:
                        values.append(k)
                    walk(v)
            elif isinstance(o, list):
                [walk(v) for v in o]
            elif isinstance(o, str):
                values.append(o)
        walk(scrubbed)
        flat = "\n".join(values)
        for v in set(secrets) | {"dQw4w9WgXcQ", "ownerzqx"}:
            self.assertNotIn(v, out, v)
            for i in range(0, len(v) - 5):
                self.assertNotIn(v[i:i + 6], flat, "%s ... %s" % (v, v[i:i + 6]))
        for key in ("params", "continuation", "entityKey", "weirdKey", "headline"):
            self.assertIn('"%s"' % key, out)

    def test_structure_survives(self):
        a = {"shelfRenderer": {"contentType": "LOCKUP_CONTENT_TYPE_VIDEO", "style": "DEFAULT",
                               "iconType": "WATCH_LATER", "badgeStyle": "BADGE_STYLE_TYPE_LIVE_NOW",
                               "size": "SMALL", "layout": "COMPACT",
                               "title": {"simpleText": "12:34"},
                               "runs": [{"text": "1,234"}],
                               "x": {"browseId": "FEwhat_to_watch", "y": "TV_SHELF_STYLE_X"},
                               "home": {"browseId": "default"},
                               "enums": {"iconType2": "PLAYLIST_ADD", "state": "PLAYLIST_LOOP_STATE_NONE",
                                         "signal": "PLAYER_PLAY_NEXT", "style": "PLAYER_STYLE"},
                               "fixed": {"playlistId": "WL", "p2": {"browseId": "VLWL"},
                                         "p3": {"browseId": "VLLL"}, "p4": {"playlistId": "LL"},
                                         "text": "Go to channel"}}}
        out = t.scrub(a)
        r = out["shelfRenderer"]
        self.assertEqual(r["contentType"], "LOCKUP_CONTENT_TYPE_VIDEO")
        self.assertEqual(r["style"], "DEFAULT")
        self.assertEqual(r["iconType"], "WATCH_LATER")
        self.assertEqual(r["badgeStyle"], "BADGE_STYLE_TYPE_LIVE_NOW")
        self.assertEqual((r["size"], r["layout"]), ("SMALL", "COMPACT"))
        self.assertEqual(r["title"]["simpleText"], "12:34")
        self.assertEqual(r["runs"][0]["text"], "1,234")
        self.assertEqual(r["x"], {"browseId": "FEwhat_to_watch", "y": "TV_SHELF_STYLE_X"})
        self.assertEqual(r["home"]["browseId"], "default")
        self.assertEqual(r["enums"], {"iconType2": "PLAYLIST_ADD", "state": "PLAYLIST_LOOP_STATE_NONE",
                                      "signal": "PLAYER_PLAY_NEXT", "style": "PLAYER_STYLE"})
        self.assertEqual(r["fixed"], {"playlistId": "WL", "p2": {"browseId": "VLWL"},
                                      "p3": {"browseId": "VLLL"}, "p4": {"playlistId": "LL"},
                                      "text": "Go to channel"})

    def test_long_numbers_do_not_survive(self):
        long21, long16 = "104857392015648392015", "1764412345678901"
        out = t.scrub({"accountId": long21, "someStamp": long16, "x": [long16], "dur": "1:02:03",
                       "count": "1,234,567", "n": "12345", "views": 1234567})
        text = json.dumps(out)
        self.assertNotIn(long21, text)
        self.assertNotIn(long16, text)
        self.assertEqual((out["dur"], out["count"], out["n"], out["views"]), ("1:02:03", "1,234,567", "12345", 1234567))
        self.assertRegex(out["accountId"], r"^opaque-\d+$")

    def test_revoke_checks_the_status(self):
        calls = []
        def fake(status):
            def post(url, body, form=False):
                calls.append((url, body, form))
                return status, {}
            return post
        import io, contextlib
        for status, ok in ((200, True), (400, False)):
            t._post = fake(status)
            buf = io.StringIO()
            with contextlib.redirect_stdout(buf):
                t.revoke("secret-token-value")
            self.assertEqual("Signed out" in buf.getvalue(), ok)
            self.assertEqual("permissions" in buf.getvalue(), not ok)
            self.assertNotIn("secret-token-value", buf.getvalue())
        self.assertEqual(calls[0], ("https://oauth2.googleapis.com/revoke", {"token": "secret-token-value"}, True))


if __name__ == "__main__":
    unittest.main()
