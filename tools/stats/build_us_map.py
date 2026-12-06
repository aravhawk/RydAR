#!/usr/bin/env python3
"""Draw the 50 states and DC as SVG paths for the website's state map.

  pip install pyshp
  python3 tools/stats/build_us_map.py [path/to/cb_2023_us_state_20m.zip]

Input: U.S. Census Bureau cartographic boundary file cb_2023_us_state_20m (1:20,000,000), public domain,
https://www2.census.gov/geo/tiger/GENZ2023/shp/cb_2023_us_state_20m.zip. Downloaded to ~/.capy/work/ws4/census if no path is given.
Output: web/content/us-map.json, {viewBox, source, states: {AL: "M..."}}. Alaska and Hawaii are drawn as
insets with the same Albers equal-area conic projections and offsets as d3's geoAlbersUsa. Shapes are
simplified to 0.35 px. The website build reads this file; it never needs pyshp or the shapefile.
"""

from __future__ import annotations

import hashlib
import io
import json
import math
import sys
import urllib.request
import zipfile
from pathlib import Path

import shapefile  # pyshp

sys.path.insert(0, str(Path(__file__).resolve().parent))
from states import BY_CODE  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
URL = "https://www2.census.gov/geo/tiger/GENZ2023/shp/cb_2023_us_state_20m.zip"
DEFAULT = Path.home() / ".capy/work/ws4/census/cb_2023_us_state_20m.zip"
OUT = ROOT / "web/content/us-map.json"
K = 1070.0
TX, TY = 480.0, 250.0
TOLERANCE = 0.35


def conic(rotate, center, parallels, scale, tx, ty):
    s0, s1 = (math.sin(math.radians(p)) for p in parallels)
    n = (s0 + s1) / 2
    c = 1 + s0 * (2 * n - s0)
    r0 = math.sqrt(c) / n

    def raw(lam, phi):
        r = math.sqrt(max(0.0, c - 2 * n * math.sin(phi))) / n
        return r * math.sin(lam * n), r0 - r * math.cos(lam * n)

    cx, cy = raw(math.radians(center[0]), math.radians(center[1]))

    def project(lon, lat):
        lam = (lon + rotate + 180) % 360 - 180
        x, y = raw(math.radians(lam), math.radians(lat))
        return tx + scale * (x - cx), ty - scale * (y - cy)

    return project


LOWER48 = conic(96, (-0.6, 38.7), (29.5, 45.5), K, TX, TY)
ALASKA = conic(154, (-2, 58.5), (55, 65), K * 0.35, TX - 0.307 * K, TY + 0.201 * K)
HAWAII = conic(157, (-3, 19.9), (8, 18), K, TX - 0.205 * K, TY + 0.212 * K)


def projector(code):
    return ALASKA if code == "AK" else HAWAII if code == "HI" else LOWER48


def simplify(points, tolerance):
    # Douglas-Peucker on a closed ring: split at the point farthest from the start so the chord has length.
    if len(points) < 4:
        return points
    split = max(range(len(points)), key=lambda i: math.hypot(points[i][0] - points[0][0], points[i][1] - points[0][1]))
    return simplify_line(points[: split + 1], tolerance)[:-1] + simplify_line(points[split:], tolerance)


def simplify_line(points, tolerance):
    if len(points) < 3:
        return points
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        a, b = stack.pop()
        (ax, ay), (bx, by) = points[a], points[b]
        dx, dy = bx - ax, by - ay
        length = math.hypot(dx, dy) or 1e-9
        far, index = 0.0, -1
        for i in range(a + 1, b):
            px, py = points[i]
            distance = abs(dy * (px - ax) - dx * (py - ay)) / length
            if distance > far:
                far, index = distance, i
        if far > tolerance:
            keep[index] = True
            stack += [(a, index), (index, b)]
    return [p for p, k in zip(points, keep) if k]


def area(points):
    return abs(sum(points[i][0] * points[i - 1][1] - points[i - 1][0] * points[i][1] for i in range(len(points)))) / 2


def main() -> None:
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(urllib.request.urlopen(URL, timeout=120).read())
    data = path.read_bytes()
    members = zipfile.ZipFile(io.BytesIO(data))
    reader = shapefile.Reader(shp=io.BytesIO(members.read("cb_2023_us_state_20m.shp")), dbf=io.BytesIO(members.read("cb_2023_us_state_20m.dbf")))
    result = {}
    for record in reader.shapeRecords():
        code = record.record["STUSPS"]
        if code not in BY_CODE:
            continue
        shape = record.shape
        starts = list(shape.parts) + [len(shape.points)]
        project = projector(code)
        pieces = []
        for a, b in zip(starts, starts[1:]):
            ring = [project(lon, lat) for lon, lat in shape.points[a:b]]
            if area(ring) < 1.0 and code != "DC":
                continue
            ring = simplify(ring, TOLERANCE)
            if len(ring) >= 4:
                pieces.append("M" + "L".join(f"{x:.1f} {y:.1f}" for x, y in ring[:-1]) + "Z")
        result[code] = "".join(pieces)
    missing = sorted(set(BY_CODE) - set(result))
    if missing:
        raise SystemExit(f"no outline for {missing}")
    ordered = {code: result[code] for code in BY_CODE}
    OUT.write_text(json.dumps({
        "viewBox": "0 0 975 610",
        "source": {"name": "U.S. Census Bureau cartographic boundary file cb_2023_us_state_20m", "url": URL, "sha256": hashlib.sha256(data).hexdigest()},
        "states": ordered,
    }, separators=(",", ":")) + "\n")
    print(f"wrote {OUT.relative_to(ROOT)} ({OUT.stat().st_size} bytes, {len(ordered)} states)")


if __name__ == "__main__":
    main()
