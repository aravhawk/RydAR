#!/usr/bin/env python3
"""Host side of the simulator UI tests (CI only, binds to 127.0.0.1).

An XCUITest cannot run simctl, so the tests ask this process to do the things only the Mac can do: play a GPX
through the simulator's location (the real Core Location path, not a mock), change privacy grants, take screenshots,
and collect the JSON lines the debug build posts for every fix and every spoken warning.

  SIM_UDID=<udid> OUT_DIR=build/ws18 python3 tools/ci/sim_host_agent.py --port 8765

Endpoints (GET unless noted; every answer is JSON):
  /ping
  /location/start?route=NAME&speed=10&interval=1    plays a named GPX fixture, generated route, or absolute GPX path
  /location/legs?file=PATH[&within=20][&max_wait=S]  plays legs.json legs in order; each next leg waits until the app
                                reports a fix within `within` m of the leg's end (or max_wait s, then counts a timeout)
  /location/set?lat=..&lon=..   /location/clear
  /privacy?action=grant|revoke|reset&service=location&bundle=org.rydar.app
  /preferences/units            reads only the simulator app's persisted display-units preference
  /history/trip-count           counts test-container trips without returning any rows
  /ui?appearance=dark|light    /ui?content_size=accessibility-extra-extra-extra-large
  /screenshot?name=login        writes OUT_DIR/screens/<name>.png
  /events/open?name=X           the next /event lines go to OUT_DIR/events/X.jsonl
  /event  (POST, one JSON object)
  /artifact?name=a/b.json (POST, raw bytes)   writes OUT_DIR/artifacts/a/b.json
  /artifact?name=a/b.json (GET)               reads it back
"""
import argparse
import json
import os
import plistlib
import re
import sqlite3
import subprocess
import threading
import time
import xml.etree.ElementTree as ET
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

ROOT = Path(__file__).resolve().parents[2]
UDID = os.environ.get("SIM_UDID", "booted")
OUT = Path(os.environ.get("OUT_DIR", ROOT / "build" / "ws18")).resolve()
GPX_DIRS = [ROOT / "fixtures", OUT / "gpx", ROOT / "fixtures" / "synthetic", ROOT / "fixtures" / "system"]
STATE = {"player": None, "events": None, "lock": threading.Lock(), "started": time.time(), "legs": None, "last_fix": None}


def meters(a, b):
    """Equirectangular distance in meters between (lat, lon) pairs; fine at leg-end scales."""
    import math
    dy = (a[0] - b[0]) * 111320
    dx = (a[1] - b[1]) * 111320 * math.cos(math.radians((a[0] + b[0]) / 2))
    return math.hypot(dx, dy)


def record_host_event(event):
    """Writes one host-side event into the open events file, next to the app's own events."""
    event["host_t"] = round(time.time() - STATE["started"], 3)
    with STATE["lock"]:
        if STATE["events"] is not None:
            STATE["events"].write(json.dumps(event, sort_keys=True) + "\n")
SAFE = re.compile(r"^[A-Za-z0-9._/-]+$")
SERVICES = {"location", "camera", "microphone", "motion", "photos", "all", "location-always"}
APPEARANCES = {"light", "dark"}


def simctl(*args, stdin=None, timeout=60):
    return subprocess.run(["xcrun", "simctl", *args], input=stdin, capture_output=True, text=True, timeout=timeout)


def gpx_points(path):
    root = ET.parse(path).getroot()
    points = []
    for element in root.iter():
        if element.tag.split("}")[-1] in ("wpt", "trkpt", "rtept"):
            points.append((float(element.attrib["lat"]), float(element.attrib["lon"])))
    return points


def find_route(name):
    if os.path.isabs(name) and Path(name).exists():
        return Path(name)
    if not SAFE.match(name) or ".." in name:
        raise ValueError("bad route name")
    for directory in GPX_DIRS:
        candidate = directory / (name if name.endswith(".gpx") else name + ".gpx")
        if candidate.exists():
            return candidate
    raise FileNotFoundError(name)


def stop_player():
    legs = STATE.get("legs")
    if legs:
        legs["cancel"].set()
        legs["thread"].join(timeout=5)
        STATE["legs"] = None
    player = STATE["player"]
    STATE["player"] = None
    if player and player.poll() is None:
        player.terminate()
        try:
            player.wait(timeout=5)
        except subprocess.TimeoutExpired:
            player.kill()


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass

    def reply(self, status, body):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def body(self):
        length = int(self.headers.get("Content-Length") or 0)
        return self.rfile.read(length) if length else b""

    def do_GET(self):
        self.route("GET")

    def do_POST(self):
        self.route("POST")

    def route(self, method):
        url = urlparse(self.path)
        query = {k: v[0] for k, v in parse_qs(url.query).items()}
        try:
            result = self.dispatch(method, url.path, query)
            if url.path in ("/privacy", "/location/start", "/location/legs", "/location/set", "/location/clear"):
                print(f"{time.strftime('%H:%M:%S')} {url.path} {query} -> {str(result)[:160]}", flush=True)
            self.reply(200, result)
        except FileNotFoundError as error:
            self.reply(404, {"ok": False, "error": f"not found: {error}"})
        except Exception as error:  # the test reads the message
            self.reply(500, {"ok": False, "error": f"{type(error).__name__}: {error}"})

    def dispatch(self, method, path, query):
        if path == "/ping":
            return {"ok": True, "udid": UDID, "uptime": round(time.time() - STATE["started"], 1)}
        if path == "/soak/arm":
            mode = os.environ.get("RYDAR_WS24_MODE")
            if not mode:
                return {"ok": True}
            script = ROOT / "tools/ci/ws24_memory.py"
            subprocess.run(["python3", str(script), "arm", "--mode", mode, "--udid", UDID,
                            "--out", str(OUT / "soak")], check=True, timeout=50)
            return {"ok": True}
        if path == "/soak/start":
            seconds = int(os.environ.get("RYDAR_SOAK_SECONDS", "0"))
            if seconds <= 0 or STATE.get("soak"):
                return {"ok": False, "error": "soak is disabled or already started"}
            corpus = os.environ.get("RYDAR_SOAK_CORPUS") == "1"
            script = "corpus_soak.py" if corpus else "simulator_soak.py"
            args = ["python3", str(ROOT / "tools/ci" / script), "sample",
                    "--seconds", str(seconds), "--out", str(OUT / "soak")]
            if corpus:
                args.extend(["--footprint", str(OUT / "process_footprint")])
            if mode := os.environ.get("RYDAR_WS24_MODE"):
                args = [
                    "python3", str(ROOT / "tools/ci/ws24_memory.py"), "sample", "--mode", mode,
                    "--seconds", str(seconds), "--udid", UDID, "--out", str(OUT / "soak"),
                ]
            STATE["soak"] = subprocess.Popen(args)
            return {"ok": True}
        if path == "/soak/status":
            summary = OUT / "soak" / "process-summary.json"
            if summary.is_file():
                return json.loads(summary.read_text())
            sampler = STATE.get("soak")
            return {"running": sampler is not None and sampler.poll() is None}
        if path == "/location/status":
            player = STATE.get("player")
            legs = STATE.get("legs")
            status = {"started": player is not None, "exit_code": player.poll() if player is not None else None}
            if legs:
                status.update({"legs": legs["count"], "leg": legs["index"], "legs_done": legs["done"].is_set(),
                               "leg_timeouts": legs.get("timeouts", 0)})
            if STATE.get("last_fix"):
                status["last_fix"] = list(STATE["last_fix"][:2])
            return status
        if path == "/location/legs":
            source = Path(query["file"])
            if not source.is_absolute():
                source = ROOT / source
            legs = json.loads(source.read_text())["legs"]
            stop_player()
            simctl("location", UDID, "clear")
            state = {"cancel": threading.Event(), "done": threading.Event(), "index": -1, "count": len(legs)}

            within = float(query.get("within", 20))
            state["timeouts"] = 0

            def play():
                # simctl plays one speed per call, so each leg is its own call. The next leg starts only when the
                # app has reported a fix near this leg's last point. A hosted simulator can deliver positions at
                # half the requested speed, and switching on wall-clock time alone then teleports the car past
                # bends (seen in run 51006877311). A leg that never arrives is logged and fails the take.
                try:
                    for index, leg in enumerate(legs):
                        if state["cancel"].is_set():
                            return
                        state["index"] = index
                        end = tuple(leg["points"][-1])
                        started = time.time()
                        text = "".join(f"{lat:.7f},{lon:.7f}\n" for lat, lon in leg["points"])
                        player = subprocess.Popen(
                            ["xcrun", "simctl", "location", UDID, "start", f"--speed={leg['speed_mps']}", "--interval=1", "-"],
                            stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, text=True)
                        STATE["player"] = player
                        player.stdin.write(text)
                        player.stdin.close()
                        limit = float(query["max_wait"]) if "max_wait" in query else max(3 * float(leg["seconds"]), float(leg["seconds"]) + 30)
                        arrived = False
                        while not state["cancel"].wait(0.25):
                            fix = STATE.get("last_fix")
                            if fix and fix[2] >= started and meters(fix[:2], end) <= within:
                                arrived = True
                                break
                            if time.time() - started > limit:
                                break
                        if state["cancel"].is_set():
                            return
                        if not arrived:
                            state["timeouts"] += 1
                        record_host_event({"type": "leg", "index": index, "arrived": arrived,
                                "seconds": round(time.time() - started, 2), "planned_seconds": leg["seconds"]})
                finally:
                    state["done"].set()

            state["thread"] = threading.Thread(target=play, daemon=True)
            STATE["legs"] = state
            state["thread"].start()
            return {"ok": True, "legs": len(legs), "seconds": round(sum(float(leg["seconds"]) for leg in legs), 1),
                    "first": legs[0]["points"][0], "last": legs[-1]["points"][-1]}
        if path == "/events/first-curve":
            with STATE["lock"]:
                log = STATE["events"]
                if log is not None:
                    for line in Path(log.name).read_text().splitlines():
                        event = json.loads(line)
                        if event.get("type") == "curve":
                            return {"warning": event}
            return {"warning": None}
        if path in ("/preferences/units", "/history/trip-count"):
            bundle = "org.rydar.app"
            container = simctl("get_app_container", UDID, bundle, "data")
            if container.returncode:
                return {"ok": False, "error": "app data container unavailable"}
            library = Path(container.stdout.strip()) / "Library"
            if path == "/history/trip-count":
                path = library / "Application Support" / "RydAR" / "passlog.sqlite"
                with sqlite3.connect(f"{path.as_uri()}?mode=ro", uri=True) as db:
                    return {"ok": True, "trips": db.execute("SELECT COUNT(*) FROM trips").fetchone()[0]}
            preferences = library / "Preferences" / f"{bundle}.plist"
            if not preferences.is_file():
                return {"ok": True, "units": None}
            with preferences.open("rb") as source:
                units = plistlib.load(source).get("rydar.units")
            return {"ok": True, "units": units if units in ("imperial", "metric") else None}
        if path == "/location/start":
            gpx = find_route(query["route"])
            points = gpx_points(gpx)
            speed, interval = float(query.get("speed", 10)), float(query.get("interval", 1))
            stop_player()
            simctl("location", UDID, "clear")
            text = "".join(f"{lat:.7f},{lon:.7f}\n" for lat, lon in points)
            soak = os.environ.get("RYDAR_WS24_MODE")
            log = (OUT / "soak/playback.log").open("a") if soak else None
            try:
                STATE["player"] = subprocess.Popen(
                    ["xcrun", "simctl", "location", UDID, "start", f"--speed={speed}", f"--interval={interval}", "-"],
                    stdin=subprocess.PIPE, stdout=log or subprocess.DEVNULL, stderr=log or subprocess.DEVNULL, text=True)
            finally:
                if log:
                    log.close()
            STATE["player"].stdin.write(text)
            STATE["player"].stdin.close()
            return {"ok": True, "route": gpx.name, "points": len(points), "speed": speed, "interval": interval, "first": points[0], "last": points[-1]}
        if path == "/location/set":
            stop_player()
            done = simctl("location", UDID, "set", f"{float(query['lat'])},{float(query['lon'])}")
            return {"ok": done.returncode == 0, "stderr": done.stderr[-300:]}
        if path == "/location/clear":
            stop_player()
            done = simctl("location", UDID, "clear")
            return {"ok": done.returncode == 0}
        if path == "/privacy":
            action, service = query["action"], query.get("service", "location")
            if action not in ("grant", "revoke", "reset") or service not in SERVICES:
                raise ValueError("bad privacy request")
            args = ["privacy", UDID, action, service]
            if query.get("bundle") and service != "all":
                args.append(query["bundle"])
            elif query.get("bundle"):
                args.append(query["bundle"])
            done = simctl(*args)
            return {"ok": done.returncode == 0, "stderr": done.stderr[-300:]}
        if path == "/ui":
            out = {}
            if "appearance" in query:
                if query["appearance"] not in APPEARANCES:
                    raise ValueError("bad appearance")
                out["appearance"] = simctl("ui", UDID, "appearance", query["appearance"]).returncode
            if "content_size" in query:
                if not re.match(r"^[a-z-]+$", query["content_size"]):
                    raise ValueError("bad content size")
                out["content_size"] = simctl("ui", UDID, "content_size", query["content_size"]).returncode
            return {"ok": all(v == 0 for v in out.values()), **out}
        if path == "/screenshot":
            name = query["name"]
            if not SAFE.match(name) or ".." in name:
                raise ValueError("bad name")
            target = OUT / "screens" / f"{name}.png"
            target.parent.mkdir(parents=True, exist_ok=True)
            done = simctl("io", UDID, "screenshot", "--type=png", str(target))
            return {"ok": done.returncode == 0, "path": str(target), "stderr": done.stderr[-300:]}
        if path == "/events/open":
            name = query["name"]
            if not SAFE.match(name) or ".." in name:
                raise ValueError("bad name")
            target = OUT / "events" / f"{name}.jsonl"
            target.parent.mkdir(parents=True, exist_ok=True)
            with STATE["lock"]:
                if STATE["events"]:
                    STATE["events"].close()
                STATE["events"] = open(target, "w", buffering=1)
            return {"ok": True, "path": str(target)}
        if path == "/event":
            record = json.loads(self.body() or b"{}")
            record["host_t"] = round(time.time() - STATE["started"], 3)
            if record.get("type") == "fix" and isinstance(record.get("lat"), (int, float)) and isinstance(record.get("lon"), (int, float)):
                STATE["last_fix"] = (record["lat"], record["lon"], time.time())
            with STATE["lock"]:
                if STATE["events"] is None:
                    target = OUT / "events" / "unscoped.jsonl"
                    target.parent.mkdir(parents=True, exist_ok=True)
                    STATE["events"] = open(target, "a", buffering=1)
                STATE["events"].write(json.dumps(record, sort_keys=True) + "\n")
            return {"ok": True}
        if path == "/artifact":
            name = query["name"]
            if not SAFE.match(name) or ".." in name:
                raise ValueError("bad name")
            target = OUT / "artifacts" / name
            if method == "POST":
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(self.body())
                return {"ok": True, "bytes": target.stat().st_size}
            if not target.exists():
                raise FileNotFoundError(name)
            return json.loads(target.read_text())
        raise FileNotFoundError(path)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=8765)
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    server = ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
    print(f"sim host agent on 127.0.0.1:{args.port}, udid {UDID}, out {OUT}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
