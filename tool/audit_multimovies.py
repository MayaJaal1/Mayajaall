#!/usr/bin/env python3
"""Inspect the public MultiMovies pages and their advertised player controls.

No media downloads, logins, challenge submission or playback URL fabrication.
"""
import concurrent.futures
import json
import re
import urllib.error
import urllib.parse
import urllib.request
from html.parser import HTMLParser

BASE = "https://m1.multimovies.living"
PATHS = [
    "/series/kauriburi-the-cursed-temple", "/provider/netflix",
    "/provider/disney-hotstar", "/series/dhai-chaal", "/provider/jio-ott",
    "/series/watchmen-105479", "/provider/zee-5", "/series/poison-176378",
    "/provider/sony-liv", "/series/indian-game-show-172976", "/provider/amazon-prime",
]
UA = "Mozilla/5.0 (Linux; Android 10) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36"

class Page(HTMLParser):
    def __init__(self):
        super().__init__()
        self.nodes = []
        self.skip = None

    def handle_starttag(self, tag, attrs):
        data = dict(attrs)
        wanted = tag in ("iframe", "video", "source", "select", "option") or any(
            key in data for key in ("data-url", "data-server-index", "data-embed"))
        classes = data.get("class", "")
        wanted = wanted or bool(re.search(r"poster-card|cinejoy|server-chip|pagination", classes))
        wanted = wanted or tag == "a" and bool(re.search(
            r"/season/|/episode/|[?&]page=|rel=.next", data.get("href", "") + str(data.get("rel", ""))))
        if wanted:
            self.nodes.append({"tag": tag, **{
                k: v for k, v in data.items()
                if k in ("id", "class", "href", "src", "value", "selected", "data-url",
                         "data-server-index", "data-embed", "data-save-title", "rel")
                or k.startswith("data-maya-")
            }})

def inspect(path):
    url = BASE + path
    try:
        request = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "text/html"})
        with urllib.request.urlopen(request, timeout=25) as response:
            body = response.read(2_000_001).decode("utf-8", errors="replace")
            effective = response.url
            status = response.status
        if len(body) > 2_000_000:
            return {"path": path, "status": "oversized"}
        if re.search(r"cf-turnstile|g-recaptcha|h-captcha|just a moment|you have been blocked", body, re.I):
            return {"path": path, "status": "access_challenge"}
        page = Page()
        page.feed(body)
        return {"path": path, "status": status, "effective": effective,
                "title": re.findall(r"<title[^>]*>(.*?)</title>", body, re.S)[:1],
                "bytes": len(body), "nodes": [n for n in page.nodes if n.get("tag") != "option" or n.get("selected") is not None][:160],
                "script_controls": re.findall(
                    r".{0,100}(?:playerServerGrid|server-chip|data-server-index|cinejoyPlayerArea|mainPlayerIframe|nativePlayerVideo|function loadServer|function selectServer).{0,260}",
                    body)[-35:]}
    except urllib.error.HTTPError as error:
        return {"path": path, "status": error.code}
    except Exception as error:
        return {"path": path, "status": type(error).__name__, "reason": str(error)[:180]}

def main():
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
        for result in pool.map(inspect, PATHS):
            print("MULTIMOVIES_PAGE " + json.dumps(result, ensure_ascii=False), flush=True)

if __name__ == "__main__":
    main()
