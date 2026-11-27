#!/usr/bin/env python3
"""The owner signs in once with a device code; this records the TV client's
signed-in answers as scrubbed test fixtures.

  python3 -I app/tool/tv_signin_fixture.py

It prints a code and a web address. Open the address on a phone, enter the code
and approve. Nothing else is printed: the tokens live in memory only (never
printed, never written, never in an error message) and the refresh token is
revoked when the tool ends, also on Ctrl-C. The repository is public, so every
saved answer is scrubbed: texts, ids, addresses and tokens are placeholders and
only the structure is kept. Standard library only.
"""
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # -I drops it
import tv_fixture  # noqa: E402

SCOPE = "http://gdata.youtube.com https://www.googleapis.com/auth/youtube-paid-content"
GRANT = "http://oauth.net/grant_type/device/1.0"
PAIR_RE = re.compile(r'clientId:"([^"]+)",u:"([^"]+)"')
OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..",
                       "native", "core", "src", "test", "resources", "tv", "signed_in")

TEXT_KEYS = {"text", "simpleText", "content", "label", "accessibilityData", "title"}
DROP_KEYS = tv_fixture.DROP_KEYS | tv_fixture.AD_KEYS | {
    "frameworkUpdates", "loggingDirectives", "serviceTrackingParams", "adSignalsInfo",
}
OPAQUE_KEYS = {"token", "continuation", "params", "playerParams", "nextContinuationData"}
URL_KEYS = {"url", "baseUrl"}
ID_SHAPE = re.compile(r"^[A-Za-z0-9_-]{11}$")
FAKE_VIDEO = re.compile(r"^v\d{10}$")
EMAIL_RE = re.compile(r"[\w.+-]+@[\w-]+\.[\w.]+")
URL_RE = re.compile(r"^(https?:)?//|^data:", re.I)


def id_shaped(s):
    """An 11-character value that looks like a video id (not a word, not an enum)."""
    if not ID_SHAPE.match(s) or FAKE_VIDEO.match(s):
        return False
    return (any(c.isdigit() for c in s) or "-" in s
            or (any(c.islower() for c in s) and any(c.isupper() for c in s)))


class Scrubber:
    """Deterministic within one run: the same original gives the same placeholder."""

    def __init__(self):
        self.maps = {}

    def _n(self, kind, original):
        m = self.maps.setdefault(kind, {})
        return m.setdefault(original, len(m) + 1)

    def video(self, s):
        return "v%010d" % self._n("v", s)

    def playlist(self, s):
        return "PL%010d" % self._n("pl", s)

    def channel(self, s):
        return "UC%022d" % self._n("uc", s)

    def text(self, s):
        return "Text %d" % self._n("t", s)

    def url(self, s):
        return "https://example.invalid/%d" % self._n("u", s)

    def opaque(self, s):
        return "CONT%d" % self._n("c", s)

    def browse(self, s):
        if s.startswith("VL"):
            return "VL" + self.playlist(s[2:])
        if s.startswith("UC"):
            return self.channel(s)
        if s.startswith("FE") or s == "default":
            return s  # page names, not personal
        return self.playlist(s)

    def string(self, key, s):
        k = (key or "").lower()
        if not s:
            return s
        if key in TEXT_KEYS:
            return self.text(s)
        if key in OPAQUE_KEYS:
            return self.opaque(s)
        if k.endswith("videoid") or key == "contentId":
            return self.video(s)
        if k.endswith("playlistid"):
            return self.playlist(s)
        if k.endswith("channelid"):
            return self.channel(s)
        if k.endswith("browseid"):
            return self.browse(s)
        if key in URL_KEYS or URL_RE.match(s):
            return self.url(s)
        if "ya29." in s or s.startswith("1//") or EMAIL_RE.search(s) or "googlevideo" in s:
            return self.text(s)
        if "ip=" in s:
            return tv_fixture.IP_RE.sub("ip=0.0.0.0", s)
        if id_shaped(s):
            return self.video(s)
        return s

    def scrub(self, o, key=None):
        if isinstance(o, dict):
            return {k: self.scrub(v, k) for k, v in o.items()
                    if k not in DROP_KEYS and "racking" not in k}
        if isinstance(o, list):
            return [self.scrub(v, key) for v in o]
        if isinstance(o, str):
            return self.string(key, o)
        return o


def scrub(answer):
    """Phase 1's rules, then every text, id and address becomes a placeholder; rows are trimmed."""
    return Scrubber().scrub(tv_fixture.trim(tv_fixture.scrub(answer)))


def first_playlist_id(o):
    """The first playlist id (PL...) in an answer, from playlistId or a VL browse id."""
    if isinstance(o, dict):
        for k, v in o.items():
            if isinstance(v, str):
                if k == "playlistId" and v.startswith("PL"):
                    return v
                if k == "browseId" and v.startswith("VLPL"):
                    return v[2:]
            else:
                r = first_playlist_id(v)
                if r:
                    return r
    elif isinstance(o, list):
        for v in o:
            r = first_playlist_id(v)
            if r:
                return r
    return None


class Failure(Exception):
    """A short message that is safe to print."""


def _post(url, body, form=False):
    data = urllib.parse.urlencode(body).encode() if form else json.dumps(body).encode()
    ctype = "application/x-www-form-urlencoded" if form else "application/json"
    req = urllib.request.Request(url, data=data, headers={
        "Content-Type": ctype, "User-Agent": tv_fixture.USER_AGENT})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            raw = r.read()
    except urllib.error.HTTPError as e:  # the answer of an OAuth refusal is JSON
        raw = e.read()
    except Exception as e:
        raise Failure("network error (%s)" % type(e).__name__) from None
    try:
        return json.loads(raw or b"{}")
    except ValueError:
        return {}


def read_client_pair():
    req = urllib.request.Request("https://www.youtube.com/tv",
                                 headers={"User-Agent": tv_fixture.USER_AGENT})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            page = r.read().decode("utf-8", "replace")
    except Exception as e:
        raise Failure("could not read the TV page (%s)" % type(e).__name__) from None
    m = PAIR_RE.search(page)
    if not m:
        raise Failure("no client pair found on the TV page")
    return m.group(1), m.group(2)


def sign_in(client_id, client_secret):
    """Device flow. Prints the code and address only. Returns (access, refresh)."""
    d = _post("https://www.youtube.com/o/oauth2/device/code", {
        "client_id": client_id, "scope": SCOPE,
        "device_id": str(uuid.uuid4()), "device_model": "ytlr::"})
    if not all(k in d for k in ("device_code", "user_code", "verification_url")):
        raise Failure("no device code was issued")
    print("On a phone or computer open: %s" % d["verification_url"])
    print("Enter this code:             %s" % d["user_code"])
    print("Waiting for you to approve ...", flush=True)
    interval = int(d.get("interval") or 5)
    deadline = time.time() + int(d.get("expires_in") or 1800)
    while time.time() < deadline:
        time.sleep(interval)
        a = _post("https://www.youtube.com/o/oauth2/token", {
            "client_id": client_id, "client_secret": client_secret,
            "code": d["device_code"], "grant_type": GRANT})
        if a.get("access_token"):
            return a["access_token"], a.get("refresh_token")
        err = a.get("error")
        if err == "authorization_pending" or err is None:
            continue
        if err == "slow_down":
            interval += 5
        elif err == "expired_token":
            raise Failure("the code expired; run the tool again")
        elif err == "access_denied":
            raise Failure("you declined the sign-in")
        else:
            raise Failure("sign-in refused (%s)" % str(err)[:40])
    raise Failure("the code expired; run the tool again")


def revoke(refresh_token):
    """Form body, never the address."""
    try:
        _post("https://oauth2.googleapis.com/revoke", {"token": refresh_token}, form=True)
        print("Signed out (the refresh token was revoked).")
    except Failure as e:
        print("Could not revoke the token: %s. Remove the app at "
              "https://myaccount.google.com/permissions" % e)


def _write(name, data):
    os.makedirs(OUT_DIR, exist_ok=True)
    with open(os.path.join(OUT_DIR, name), "w", encoding="utf-8") as f:
        if isinstance(data, str):
            f.write(data)
        else:
            json.dump(data, f, ensure_ascii=False, indent=1)
            f.write("\n")


def record(access):
    """Ask the browse endpoint signed in and write each scrubbed answer."""
    auth = {"Authorization": "Bearer " + access}
    pages = [("home", "default"), ("subscriptions", "FEsubscriptions"), ("history", "FEhistory"),
             ("library", "FElibrary"), ("watch_later", "VLWL"), ("liked", "VLLL")]
    lines, library = [], None
    steps = pages + [("playlist", None)]
    for name, bid in steps:
        if name == "playlist":
            pid = first_playlist_id(library) if library else None
            if not pid:
                lines.append("playlist\t(no playlist found in the library answer)")
                continue
            bid, shown = "VL" + pid, "VL<first playlist of the library>"
        else:
            shown = bid
        try:
            raw = tv_fixture.fetch("browse", {"browseId": bid}, auth)
        except urllib.error.HTTPError as e:
            lines.append("%s\t%s\tfailed: HTTP %d" % (name, shown, e.code))
            print("%s: HTTP %d" % (name, e.code))
            continue
        except Exception as e:
            lines.append("%s\t%s\tfailed: %s" % (name, shown, type(e).__name__))
            print("%s: failed (%s)" % (name, type(e).__name__))
            continue
        if name == "library":
            library = raw
        _write(name + ".json", scrub(raw))
        lines.append("%s\t%s" % (name, shown))
        print("%s: recorded" % name)
    _write("browse_ids.txt", "\n".join(lines) + "\n")


def main():
    refresh = None
    try:
        client_id, client_secret = read_client_pair()
        access, refresh = sign_in(client_id, client_secret)
        record(access)
        return 0
    except Failure as e:
        print("Stopped: %s" % e)
        return 1
    except KeyboardInterrupt:
        print("Interrupted.")
        return 1
    except Exception as e:  # no traceback: it could carry a request body
        print("Stopped: unexpected %s" % type(e).__name__)
        return 1
    finally:
        if refresh:
            revoke(refresh)


if __name__ == "__main__":
    sys.exit(main())
