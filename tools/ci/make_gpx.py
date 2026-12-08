#!/usr/bin/env python3
"""Writes simulator GPX routes for states other than Arkansas, from curves that are already in the repo.

  python3 tools/ci/make_gpx.py --out fixtures/synthetic

What these are, plainly: each route is a real curve's own stored vertices (OpenStreetMap-derived records for DC, RI and
Oklahoma City, the same curves the RYDU and state-pack test fixtures hold) with a synthetic straight run-up of 350 m
along the curve's first tangent and a 150 m straight run-out along its last. They are inputs for the simulator's
location playback. They are not surveyed driving routes and they are not recommendations to drive anywhere.
Output is deterministic, so CI regenerates it and fails if the committed files differ.
"""
import argparse
import json
import math
import re
from pathlib import Path

import fixture_data

APPROACH_M = 350.0
EXIT_M = 150.0
STEP_M = 10.0
M_PER_DEG_LAT = 111_320.0


def to_local(points):
    lon0, lat0 = points[0]
    scale = M_PER_DEG_LAT * math.cos(math.radians(lat0))
    return lon0, lat0, scale, [((lon - lon0) * scale, (lat - lat0) * M_PER_DEG_LAT) for lon, lat in points]


def direction(local, from_end):
    pts = list(reversed(local)) if from_end else local
    for point in pts[1:]:
        dx, dy = point[0] - pts[0][0], point[1] - pts[0][1]
        length = math.hypot(dx, dy)
        if length >= 8.0:
            return dx / length, dy / length
    raise ValueError("curve too short")


def route_points(coords):
    lon0, lat0, scale, local = to_local(coords)
    hx, hy = direction(local, False)
    tx, ty = direction(local, True)
    path = [(local[0][0] - hx * APPROACH_M, local[0][1] - hy * APPROACH_M)] + local
    path.append((local[-1][0] - tx * EXIT_M, local[-1][1] - ty * EXIT_M))
    dense = [path[0]]
    for a, b in zip(path, path[1:]):
        length = math.hypot(b[0] - a[0], b[1] - a[1])
        steps = max(1, math.ceil(length / STEP_M))
        for i in range(1, steps + 1):
            dense.append((a[0] + (b[0] - a[0]) * i / steps, a[1] + (b[1] - a[1]) * i / steps))
    return [(lon0 + x / scale, lat0 + y / M_PER_DEG_LAT) for x, y in dense]


def write_gpx(path, name, desc, points, speed):
    lines = ["<?xml version='1.0' encoding='utf-8'?>",
             '<gpx xmlns="http://www.topografix.com/GPX/1/1" version="1.1" creator="RydAR tools/ci/make_gpx.py">',
             f"  <metadata><name>{name}</name><desc>{desc}</desc></metadata>"]
    seconds = 0.0
    for index, (lon, lat) in enumerate(points):
        if index:
            previous = points[index - 1]
            dx = (lon - previous[0]) * M_PER_DEG_LAT * math.cos(math.radians(lat))
            dy = (lat - previous[1]) * M_PER_DEG_LAT
            seconds += math.hypot(dx, dy) / speed
        lines.append(f'  <wpt lat="{lat:.9f}" lon="{lon:.9f}"><ele>0</ele><time>2026-10-25T03:{int(seconds) // 60:02d}:{seconds % 60:06.3f}Z</time></wpt>')
    lines.append("</gpx>")
    Path(path).write_text("\n".join(lines) + "\n")
    return round(seconds, 1)


def slug(text):
    return re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)

    picks = []
    mini = fixture_data.mini_export_curves()
    for state in ("DC", "RI"):
        candidates = sorted((c for c in mini if c["state"] == state and len(c["coordinates"]) >= 5 and c["road"]), key=lambda c: (c["radius_ft"], c["road"]))
        picks += [(c, "rydu-mini") for c in candidates[:2]]
    picks += [(c, "state-pack-OK") for c in fixture_data.oklahoma_curves() if c["id"] == "40109-14-121611"]

    index = []
    for curve, source in picks:
        state = curve.get("state") or "OK"
        road = curve.get("road") or curve.get("road_name")
        name = f"{state.lower()}-{slug(road)}"
        speed = 12.0
        points = route_points(curve["coordinates"])
        desc = (f"Synthetic simulator route: real stored vertices of {road} ({state}, radius {curve['radius_ft']:.0f} ft) from the repo's {source} fixture, "
                f"with a {APPROACH_M:.0f} m straight run-up and {EXIT_M:.0f} m run-out. Not a surveyed driving route.")
        seconds = write_gpx(args.out / f"{name}.gpx", f"{road} ({state}) synthetic approach", desc, points, speed)
        index.append({"name": name, "state": state, "road": road, "radius_ft": round(curve["radius_ft"], 1), "source": source,
                      "speed_mps": speed, "waypoints": len(points), "seconds": seconds, "start": [round(points[0][1], 6), round(points[0][0], 6)]})
    (args.out / "index.json").write_text(json.dumps(index, indent=2) + "\n")
    print(json.dumps(index, indent=2))


if __name__ == "__main__":
    main()
