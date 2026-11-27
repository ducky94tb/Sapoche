#!/usr/bin/env python3
"""Record one answer of YouTube's TV client (TVHTML5) as a scrubbed test fixture.

  python3 -I app/tool/tv_fixture.py <endpoint> '<json fields>' <out.json>

  python3 -I app/tool/tv_fixture.py search '{"query":"lofi"}' out.json

The repository is public, so the saved answer carries no personal data: stream
addresses (googlevideo.com), the requester's IP, tracking parameters and visitor
data are removed; long shelves are trimmed. Standard library only.
"""
import json
import re
import sys
import urllib.request

CLIENT_VERSION = "7.20251119.10.00"
USER_AGENT = (
    "Mozilla/5.0 (ChromiumStylePlatform) Cobalt/25.lts.30.1034943-gold "
    "(unlike Gecko), Unknown_TV_Unknown_0/Unknown (Unknown, Unknown)"
)
DROP_KEYS = {
    "reelPlayerOverlayRenderer",
    "trackingParams",
    "clickTrackingParams",
    "visitorData",
    "responseContext",
}
# Ads are never kept: not fetched, not followed, not recorded.
AD_KEYS = {"adSlotRenderer", "adPlacementRenderer", "adBreakServiceRenderer"}
MAX_SHELVES = 3
MAX_ITEMS = 4
IP_RE = re.compile(r"ip=[^&\s\"\\]*")


def fetch(endpoint, fields, extra_headers=None):
    body = {
        "context": {
            "client": {
                "clientName": "TVHTML5",
                "clientVersion": CLIENT_VERSION,
                "hl": "en",
                "gl": "US",
            }
        }
    }
    body.update(fields)
    headers = {
        "Content-Type": "application/json",
        "X-YouTube-Client-Name": "7",
        "X-YouTube-Client-Version": CLIENT_VERSION,
        "User-Agent": USER_AGENT,
    }
    headers.update(extra_headers or {})
    req = urllib.request.Request(
        "https://www.youtube.com/youtubei/v1/%s?prettyPrint=false" % endpoint,
        data=json.dumps(body).encode(),
        headers=headers,
    )
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.load(r)


def _bad(v):
    return isinstance(v, str) and "googlevideo.com" in v


def _slim_menu(menu):
    """A long-press menu keeps only its 'Go to channel' item (the card's channel id)."""
    items = menu.get("items")
    if not isinstance(items, list):
        return menu
    keep = [
        i for i in items
        if isinstance(i, dict)
        and "Go to channel" in json.dumps(i.get("menuNavigationItemRenderer", {}).get("text", {}))
    ]
    return dict(menu, items=keep) if keep else menu


def scrub(o):
    """Drop private keys and stream addresses, neutralise ip= everywhere."""
    if isinstance(o, dict):
        if isinstance(o.get("menuRenderer"), dict):
            o = dict(o, menuRenderer=_slim_menu(o["menuRenderer"]))
        return {
            k: scrub(v)
            for k, v in o.items()
            if k not in DROP_KEYS | AD_KEYS and not _bad(v)
        }
    if isinstance(o, list):
        return [
            scrub(v)
            for v in o
            if not _bad(v) and not (isinstance(v, dict) and AD_KEYS & v.keys())
        ]
    if isinstance(o, str):
        if o.startswith("data:") and len(o) > 200:  # sign-in QR code images
            return o.split(",", 1)[0] + ","
        return IP_RE.sub("ip=0.0.0.0", o)
    return o


def _kind(item):
    if isinstance(item, dict):
        lv = item.get("lockupViewModel")
        if isinstance(lv, dict) and lv.get("contentType"):
            return lv["contentType"]
        for k in item:
            return k
    return None


def _trim_items(items, limit=MAX_ITEMS):
    """First MAX_ITEMS items, plus the first item of every kind not yet kept."""
    kept = list(items[:limit])
    seen = {_kind(i) for i in kept}
    for i in items[limit:]:
        k = _kind(i)
        if k not in seen:
            seen.add(k)
            kept.append(i)
    return kept


def _row_items(shelf):
    r = shelf.get("shelfRenderer", {}).get("content", {}).get("horizontalListRenderer")
    return r.get("items") if isinstance(r, dict) and isinstance(r.get("items"), list) else None


def _trim_list(lst):
    shelves = [i for i, e in enumerate(lst) if isinstance(e, dict) and "shelfRenderer" in e]
    if not shelves:
        return lst
    for i in shelves:
        items = _row_items(lst[i])
        if items is not None:
            lst[i]["shelfRenderer"]["content"]["horizontalListRenderer"]["items"] = _trim_items(items)
    keep = set(shelves[:MAX_SHELVES])
    seen = set()
    for i in shelves[:MAX_SHELVES]:
        seen |= {_kind(x) for x in (_row_items(lst[i]) or [])}
    for i in shelves[MAX_SHELVES:]:
        kinds = {_kind(x) for x in (_row_items(lst[i]) or [])}
        if kinds - seen:
            keep.add(i)
            seen |= kinds
    return [e for i, e in enumerate(lst) if i not in shelves or i in keep]


def trim(o):
    if isinstance(o, dict):
        out = {k: trim(v) for k, v in o.items()}
        if isinstance(out.get("clusterRenderer"), dict):
            c = out["clusterRenderer"]
            if isinstance(c.get("items"), list):
                c["items"] = _trim_items(c["items"], 2)  # clusters are big
        if isinstance(out.get("clusters"), list):
            out["clusters"] = out["clusters"][:2]
        sd = out.get("structuredDescriptionContentRenderer")
        if isinstance(sd, dict) and isinstance(sd.get("items"), list):
            sd["items"] = sd["items"][:MAX_ITEMS]
        if isinstance(out.get("engagementPanels"), list):  # comments, chapters, description
            out["engagementPanels"] = out["engagementPanels"][:MAX_SHELVES]
        if isinstance(out.get("markers"), list):  # chapter markers
            out["markers"] = out["markers"][:MAX_ITEMS]
        return out
    if isinstance(o, list):
        return _trim_list([trim(v) for v in o])
    return o


def main(argv):
    if len(argv) != 4:
        sys.exit(__doc__)
    data = trim(scrub(fetch(argv[1], json.loads(argv[2]))))
    with open(argv[3], "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1)
        f.write("\n")


if __name__ == "__main__":
    main(sys.argv)
