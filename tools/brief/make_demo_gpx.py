#!/usr/bin/env python3
"""Build the Curve Brief two-bend demo route from the bundled Arkansas curve file.

Shaffer Rd, Benton County. The route strings together the stored vertices of seven consecutive
bundled curves (007-6676-7196 through 7207 in road order) with straight connectors between them, plus
a 300 m straight run-up and a 200 m run-out. It is a simulator input in the style of
fixtures/old-wire-approach.gpx, not a surveyed centerline or a recommended route.

The demo pair: 007-6676-7198 (R 222 ft) after more than 1 km with no warnable bend, and
007-6676-7200 (R 221 ft) 20 m after the 92 ft bend 007-6676-7199. Same advice, different forecast.

    python3 tools/brief/make_demo_gpx.py > ios/RydAR/DemoRoutes/shaffer-rd-two-bends.gpx
"""
import json
import math
import sqlite3
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ORDER = ["007-6676-7196", "007-6676-7197", "007-6676-7198", "007-6676-7199",
         "007-6676-7200", "007-6676-7207", "007-6676-7206"]


def meters(a, b):
    return math.hypot((a[1] - b[1]) * 111320, (a[0] - b[0]) * 111320 * math.cos(math.radians(a[1])))


def extend(a, b, distance):
    """The point `distance` meters beyond b, continuing the line a -> b. Points are [lon, lat]."""
    length = meters(a, b)
    t = distance / length
    return [b[0] + (b[0] - a[0]) * t, b[1] + (b[1] - a[1]) * t]


def densify(a, b, step=25.0):
    n = max(1, int(meters(a, b) // step))
    return [[a[0] + (b[0] - a[0]) * i / n, a[1] + (b[1] - a[1]) * i / n] for i in range(1, n)]


def main():
    db = sqlite3.connect(ROOT / "ios/RydAR/curves.sqlite")
    curves = []
    for cid in ORDER:
        row = db.execute("SELECT coordinates_json FROM curves WHERE id = ?", (cid,)).fetchone()
        if row is None:
            sys.exit(f"missing curve {cid}")
        curves.append(json.loads(row[0]))
    # Orient each curve so it continues from the previous one.
    for i in range(1, len(curves)):
        end = curves[i - 1][-1]
        if meters(end, curves[i][-1]) < meters(end, curves[i][0]):
            curves[i] = curves[i][::-1]
    if meters(curves[0][0], curves[1][0]) < meters(curves[0][-1], curves[1][0]):
        curves[0] = curves[0][::-1]
    path = [extend(curves[0][1], curves[0][0], 300)]
    path += densify(path[0], curves[0][0])
    for i, line in enumerate(curves):
        if i > 0:
            path += densify(path[-1], line[0])
        path += line
    tail = extend(path[-2], path[-1], 200)
    path += densify(path[-1], tail) + [tail]
    out = ["<?xml version='1.0' encoding='utf-8'?>",
           '<gpx xmlns="http://www.topografix.com/GPX/1/1" version="1.1" creator="RydAR tools/brief/make_demo_gpx.py">',
           "  <metadata><name>Shaffer Rd two-bend demo</name><desc>Synthetic simulator route over the stored vertices "
           "of seven bundled Shaffer Rd curves (Benton County, AR) with straight connectors, a 300 m run-up and a 200 m "
           "run-out. Not a surveyed driving route.</desc></metadata>"]
    for lon, lat in path:
        out.append(f'  <wpt lat="{lat:.9f}" lon="{lon:.9f}"><ele>0</ele></wpt>')
    out.append("</gpx>")
    print("\n".join(out))


if __name__ == "__main__":
    main()
