#!/usr/bin/env python3
"""Speed schedule for the Curve Brief demo recording.

`simctl location start` plays waypoints at one constant speed, so the demo drive is cut into legs of
constant speed that follow the brief's driver: cruise on open road, brake before each bend to its
advice, hold it through the bend, speed up after it. Inputs are the brief JSON for the demo route
(`replay brief ... --out`) and the route GPX. Outputs:

  fixtures/brief-demo/legs.json           legs for fixtures/run-brief-demo.sh and `replay recap --profile legs`
  fixtures/brief-demo/shaffer-rd-drive.gpx the same drive with one timestamped point per second, for
                                           Xcode > Debug > Simulate Location on a device
  fixtures/brief-demo/shaffer-rd-start.gpx one point at the route start, to park the device for the brief

    python3 tools/brief/make_demo_drive.py build/brief-demo.json ios/RydAR/DemoRoutes/shaffer-rd-two-bends.gpx
"""
import json
import math
import re
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "fixtures/brief-demo"
MPH = 2.23694
BRAKING = 2.5     # m/s^2, comfortable braking
STEP = 50.0       # m, profile resolution
MERGE = 3.5       # m/s, adjacent pieces closer than this share a leg
MIN_SPEED = 3.0   # m/s


def meters(a, b):
    return math.hypot((a[1] - b[1]) * 111320 * math.cos(math.radians(a[0])), (a[0] - b[0]) * 111320)


def main():
    brief = json.load(open(sys.argv[1]))["briefs"][0]
    text = Path(sys.argv[2]).read_text()
    points = [(float(a), float(b)) for a, b in re.findall(r'<wpt lat="([-0-9.]+)" lon="([-0-9.]+)"', text)]
    cumulative = [0.0]
    for i in range(1, len(points)):
        cumulative.append(cumulative[-1] + meters(points[i - 1], points[i]))
    total = cumulative[-1]
    cruise = brief["cruise_mph"] / MPH
    accel = 1.0
    bends = sorted(brief["bends"], key=lambda b: b["entry_m"])

    def speed(s):
        v = cruise
        last_exit, exit_speed = 0.0, cruise
        for b in bends:
            advice = max(MIN_SPEED, b["advice_mph"] / MPH)
            if s < b["entry_m"]:
                v = min(v, math.sqrt(advice ** 2 + 2 * BRAKING * (b["entry_m"] - s)))
            elif s <= b["exit_m"]:
                v = min(v, advice)
            if s > b["exit_m"]:
                arrive = min(cruise, math.sqrt(exit_speed ** 2 + 2 * accel * max(0, b["entry_m"] - last_exit)))
                exit_speed = min(arrive, advice)
                last_exit = max(last_exit, b["exit_m"])
        if s > last_exit:
            v = min(v, math.sqrt(exit_speed ** 2 + 2 * accel * (s - last_exit)))
        return max(MIN_SPEED, min(cruise, v))

    def at(s):
        s = min(max(0, s), total)
        i = max(0, min(len(points) - 2, next((k for k in range(1, len(cumulative)) if cumulative[k] >= s), len(points) - 1) - 1))
        span = cumulative[i + 1] - cumulative[i]
        t = (s - cumulative[i]) / span if span else 0
        return (points[i][0] + (points[i + 1][0] - points[i][0]) * t, points[i][1] + (points[i + 1][1] - points[i][1]) * t)

    pieces = []
    s = 0.0
    while s < total:
        e = min(total, s + STEP)
        pieces.append([s, e, speed((s + e) / 2)])
        s = e
    legs = []
    for a, b, v in pieces:
        if legs and abs(legs[-1]["speed_mps"] - v) < MERGE:
            leg = legs[-1]
            length = leg["end_m"] - leg["start_m"]
            leg["speed_mps"] = (leg["speed_mps"] * length + v * (b - a)) / (length + b - a)
            leg["end_m"] = b
        else:
            legs.append({"start_m": a, "end_m": b, "speed_mps": v})
    for leg in legs:
        leg["speed_mps"] = round(leg["speed_mps"], 1)
        inner = [at(leg["start_m"])]
        inner += [points[i] for i, c in enumerate(cumulative) if leg["start_m"] < c < leg["end_m"]]
        inner.append(at(leg["end_m"]))
        leg["points"] = [[round(p[0], 7), round(p[1], 7)] for p in inner]
        leg["seconds"] = round((leg["end_m"] - leg["start_m"]) / leg["speed_mps"], 2)
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "legs.json").write_text(json.dumps({"route": brief["route"], "cruise_mph": brief["cruise_mph"], "legs": legs}, indent=1) + "\n")

    # One point per second along the legs, timestamped, for Xcode location simulation.
    start = datetime(2026, 12, 20, 15, 0, 0, tzinfo=timezone.utc)
    lines = ["<?xml version='1.0' encoding='utf-8'?>",
             '<gpx xmlns="http://www.topografix.com/GPX/1/1" version="1.1" creator="RydAR tools/brief/make_demo_drive.py">',
             "  <metadata><name>Shaffer Rd two-bend demo drive</name><desc>The demo route at the brief's speeds, one "
             "point per second. Simulator and device input only.</desc></metadata>"]
    s, t = 0.0, 0.0
    leg_index = 0
    while s <= total:
        while leg_index < len(legs) - 1 and s >= legs[leg_index]["end_m"]:
            leg_index += 1
        lat, lon = at(s)
        stamp = (start + timedelta(seconds=t)).strftime("%Y-%m-%dT%H:%M:%SZ")
        lines.append(f'  <wpt lat="{lat:.7f}" lon="{lon:.7f}"><time>{stamp}</time></wpt>')
        s += legs[leg_index]["speed_mps"]
        t += 1
    lines.append("</gpx>")
    (OUT / "shaffer-rd-drive.gpx").write_text("\n".join(lines) + "\n")

    # One point at the route start, to park a device there while the brief is read.
    lat, lon = at(0)
    (OUT / "shaffer-rd-start.gpx").write_text(
        "<?xml version='1.0' encoding='utf-8'?>\n"
        '<gpx xmlns="http://www.topografix.com/GPX/1/1" version="1.1" creator="RydAR tools/brief/make_demo_drive.py">\n'
        f'  <wpt lat="{lat:.7f}" lon="{lon:.7f}"><name>Shaffer Rd demo start</name></wpt>\n</gpx>\n')
    print(f"{len(legs)} legs, {sum(l['seconds'] for l in legs):.0f} s, {int(t)} timed points")


if __name__ == "__main__":
    main()
