#!/usr/bin/env python3
"""Run the app's normal player controls and media observer in Chromium."""
import asyncio
import json
import pathlib
import re
from urllib.parse import urlsplit
from playwright.async_api import async_playwright

ROOT = pathlib.Path(__file__).resolve().parents[1]
BASE = "https://m1.multimovies.living"
SLUGS = ["kauriburi-the-cursed-temple", "dhai-chaal", "watchmen-105479",
         "poison-176378", "indian-game-show-172976"]
UA = "Mozilla/5.0 (Linux; Android 10) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36"

def dart_script(name):
    text = (ROOT / "lib" / name).read_text()
    name = '_playerScript' if name == 'maya_catalog_player_script.dart' else 'mayaCinemaObserverScript'
    return text.split("const " + name + " = r'''", 1)[1].split("'''", 1)[0]

OBSERVER = dart_script("maya_cinema_observer.dart")
PLAYER = dart_script("maya_catalog_player_script.dart")

async def inspect(browser, slug, gate):
    async with gate:
        context = await browser.new_context(user_agent=UA, viewport={"width": 640, "height": 360})
        result = {"slug": slug, "status": "unavailable", "attempts": []}
        events = []
        def receive(_binding, raw):
            try:
                data = json.loads(raw)
                if isinstance(data, dict):
                    events.append(data)
            except (TypeError, ValueError):
                pass
        await context.expose_binding("mayaAuditMedia", receive)
        await context.add_init_script("window.MayaCinemaMedia={postMessage:raw=>window.mayaAuditMedia(raw)};" + OBSERVER)
        page = await context.new_page()
        try:
            for index in range(7):
                events.clear()
                await page.goto(BASE + "/series/" + slug, wait_until="domcontentloaded", timeout=25000)
                script = (PLAYER.replace("__MAYA_ORIGIN__", json.dumps(BASE))
                          .replace("__MAYA_SERVER__", str(index))
                          .replace("__MAYA_SEASON__", "1").replace("__MAYA_EPISODE__", "1"))
                for tick in range(45):
                    await page.evaluate(script)
                    await asyncio.sleep(.4)
                    if any(event.get("type") in ("media", "protected", "sourceError") for event in events):
                        break
                media = next((event for event in events if event.get("type") == "media"), None)
                frames = []
                if media:
                    await asyncio.sleep(1.5)
                for frame in page.frames:
                    try:
                        videos = await frame.evaluate("Array.from(document.querySelectorAll('video')).map(v=>({ready:v.readyState,duration:Number.isFinite(v.duration)?v.duration:0,position:v.currentTime,width:v.videoWidth,error:v.error?.code||0}))")
                        frames.append({"host": urlsplit(frame.url).hostname, "path": urlsplit(frame.url).path[:160],
                                       "videos": videos})
                    except Exception:
                        pass
                attempt = {"server": index, "frames": frames,
                           "events": [{"type": e.get("type"), "host": urlsplit(e.get("frame", "")).hostname,
                                       "duration": e.get("duration"), "reason": e.get("reason")} for e in events]}
                result["attempts"].append(attempt)
                if media:
                    playing = any(v["position"] > .5 and v["width"] > 0 and not v["error"]
                                  for f in frames for v in f["videos"])
                    result["status"] = "playing" if playing else "metadata_ready"
                    result["server"] = index
                    break
        except Exception as error:
            result["reason"] = type(error).__name__ + ": " + str(error).splitlines()[0][:200]
        finally:
            await context.close()
        print("MULTIMOVIES_PLAYBACK " + json.dumps(result), flush=True)

async def main():
    async with async_playwright() as p:
        browser = await p.chromium.launch(args=["--autoplay-policy=no-user-gesture-required"])
        try:
            gate = asyncio.Semaphore(2)
            await asyncio.gather(*(inspect(browser, slug, gate) for slug in SLUGS))
        finally:
            await browser.close()

if __name__ == "__main__":
    asyncio.run(main())
