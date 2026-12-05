#!/usr/bin/env python3
"""Generate 1 Hz simulated fixes on pinned real road centerlines (Python standard library).

Typical use: python3 tools/replay/corpus_routes.py --reference reference.sqlite
  --arkansas ios/RydAR/curves.sqlite --out routes
For an offline simulator export without SQLite: use --gpx-only --out routes.
The bundled centerlines are used unless a pinned response is found in --cache.
"""

import argparse
from bisect import bisect_right
from contextlib import closing
import gzip
import hashlib
import json
from math import atan2, cos, degrees, floor, hypot, radians, sin, sqrt
from pathlib import Path
import random
import sqlite3
import time
from urllib.parse import urlencode
from urllib.request import Request, urlopen
from xml.etree import ElementTree as ET

from corpus_expected import sidecar


HERE = Path(__file__).resolve().parent
EARTH = 6_371_008.8
OSRM = "https://router.project-osrm.org/route/v1/driving/"
ODBL = "© OpenStreetMap contributors; ODbL 1.0, https://www.openstreetmap.org/copyright"
CENSUS = "https://tigerweb.geo.census.gov/arcgis/rest/services/TIGERweb/State_County/MapServer/0/query?"
PROFILE = {
    "urban": (12, 1.6, 2.2, 1.7),
    "rural": (20, 1.4, 2.1, 1.9),
    "highway": (28, 1.3, 1.9, 1.8),
    "gravel": (12, 1.0, 1.5, 1.3),
}


def metric(a, b):
    return (radians(b[0] - a[0]) * EARTH * cos(radians((b[1] + a[1]) / 2)),
            radians(b[1] - a[1]) * EARTH)


def heading(a, b):
    x, y = metric(a, b)
    return degrees(atan2(x, y)) % 360


def angle(a, b):
    return abs((a - b + 180) % 360 - 180)


class Centerline:
    def __init__(self, points):
        self.points = [points[0]]
        self.s = [0.0]
        self.grid = {}
        for next_point in points[1:]:
            p = self.points[-1]
            length = hypot(*metric(p, next_point))
            if length < 0.01:
                continue
            idx = len(self.points) - 1
            self.points.append(next_point)
            self.s.append(self.s[-1] + length)
            x0, y0 = map(min, zip(p, next_point))
            x1, y1 = map(max, zip(p, next_point))
            for x in range(floor(x0 * 2000), floor(x1 * 2000) + 1):
                for y in range(floor(y0 * 2000), floor(y1 * 2000) + 1):
                    self.grid.setdefault((x, y), []).append(idx)
        self.length = self.s[-1]

    def point(self, s):
        s = min(max(0, s), self.length)
        i = min(bisect_right(self.s, s) - 1, len(self.s) - 2)
        f = (s - self.s[i]) / (self.s[i + 1] - self.s[i])
        return tuple(a + f * (b - a) for a, b in zip(self.points[i], self.points[i + 1]))

    def project(self, p, limit=18, unique=False):
        x, y = p
        dx = degrees(limit / (EARTH * cos(radians(y))))
        dy = degrees(limit / EARTH)
        indices = set()
        for i in range(floor((x - dx) * 2000), floor((x + dx) * 2000) + 1):
            for j in range(floor((y - dy) * 2000), floor((y + dy) * 2000) + 1):
                indices.update(self.grid.get((i, j), ()))
        hits = []
        for i in sorted(indices):
            a, b = self.points[i:i + 2]
            vx, vy = metric(a, b)
            px, py = metric(a, p)
            f = min(1, max(0, (px * vx + py * vy) / (vx * vx + vy * vy)))
            gap = hypot(px - f * vx, py - f * vy)
            if gap <= limit:
                hits.append((self.s[i] + f * (self.s[i + 1] - self.s[i]), gap))
        if not hits:
            return None
        station, gap = min(hits, key=lambda hit: hit[1])
        if unique and any(abs(s - station) > 25 and d <= max(8, gap + 3) for s, d in hits):
            return None
        return station, gap


def geometry(seed, cache, fetch, reverse, bundle):
    name, _, _, _, points, hashes = seed
    direction = "reverse" if reverse else "forward"
    expected = hashes[direction]
    if isinstance(points, str):
        tree = ET.parse(HERE.parents[1] / points)
        locations = tree.findall(".//{*}wpt") or tree.findall(".//{*}trkpt")
        path = [[float(p.attrib["lon"]), float(p.attrib["lat"])] for p in locations]
        if reverse:
            path.reverse()
        source = {"kind": "repository_gpx", "path": points, "provider": "Arkansas GIS Office"}
        stops = []
    else:
        if reverse:
            points = points[::-1]
        waypoints = ";".join(",".join(map(str, p)) for p in points)
        url = OSRM + waypoints + "?overview=full&geometries=geojson&alternatives=false"
        key = f"{name}-reverse" if reverse else name
        cached = cache / f"{key}.json" if cache else None
        if cached and cached.exists():
            body = json.loads(cached.read_text())
        elif key in bundle:
            body = bundle[key]
        elif fetch:
            time.sleep(1)
            request = Request(url, headers={"User-Agent": "RydAR research replay corpus/1.0"})
            with urlopen(request, timeout=25) as response:
                body = json.load(response)
        else:
            raise ValueError(f"{key}: missing pinned road geometry; restore the bundle or pass --fetch")
        if body.get("code") != "Ok":
            raise ValueError(f"{name}: OSRM error {body.get('code')}")
        data = body["routes"][0]
        path = data["geometry"]["coordinates"]
        stops = [w["location"] for w in body["waypoints"][1:-1]]
        if len(body["waypoints"]) != len(points):
            raise ValueError(f"{name}: unexpected OSRM waypoint count")
        snaps = [round(hypot(*metric(p, w["location"])), 1) for p, w in zip(points, body["waypoints"])]
        if max(snaps) > 3000:
            raise ValueError(f"{name}: waypoint snapped more than 3 km ({snaps})")
        source = {"kind": "osm_osrm", "url": url, "attribution": ODBL,
                  "waypoint_names": [w["name"] for w in body["waypoints"]], "waypoint_snap_m": snaps}
    digest = hashlib.sha256(json.dumps([path, stops], separators=(",", ":")).encode()).hexdigest()
    if digest != expected:
        raise ValueError(f"{name}: geometry drift: expected {expected}, got {digest}")
    source["geometry_sha256"] = digest
    source["fixes"] = "simulated"
    line = Centerline(path)
    if not 350 <= line.length <= 30_000:
        raise ValueError(f"{name}: unexpected length {line.length:.0f} m")
    if not isinstance(points, str) and cached and not cached.exists() and key not in bundle:
        cached.write_text(json.dumps(body, separators=(",", ":")) + "\n")
    return line, stops, source


def boundary(state, cache, fetch, expected, bundle):
    path = cache / f"boundary-{state}.geojson" if cache else None
    url = CENSUS + urlencode({"where": f"STUSAB='{state}'", "outFields": "STUSAB",
                             "returnGeometry": "true", "outSR": 4326, "maxAllowableOffset": 0.00012,
                             "geometryPrecision": 6, "f": "geojson"})
    if path and path.exists():
        data = json.loads(path.read_bytes())
    elif state in bundle:
        data = bundle[state]
    elif fetch:
        with urlopen(url, timeout=40) as response:
            data = json.load(response)
    else:
        raise ValueError(f"{state}: missing pinned TIGERweb boundary; restore the bundle or pass --fetch")
    geom, = (f["geometry"] for f in data["features"] if f["properties"]["STUSAB"] == state)
    digest = hashlib.sha256(json.dumps(geom, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
    if digest != expected:
        raise ValueError(f"{state}: Census boundary drift: expected {expected}, got {digest}")
    if path and not path.exists() and state not in bundle:
        path.write_text(json.dumps(data, separators=(",", ":")) + "\n")
    polygons = geom["coordinates"] if geom["type"] == "MultiPolygon" else [geom["coordinates"]]
    rings = []
    for polygon in polygons:
        for ring in polygon:
            xs, ys = zip(*ring)
            rings.append((min(xs), min(ys), max(xs), max(ys), ring))
    return rings, {"kind": "us_census_tigerweb", "url": url, "geometry_sha256": digest,
                   "license": "Public domain (U.S. Census Bureau)"}


def contains(rings, p):
    x, y = p
    inside = False
    for lo_x, lo_y, hi_x, hi_y, ring in rings:
        if not (lo_x <= x <= hi_x and lo_y <= y <= hi_y):
            continue
        for (a, b), (c, d) in zip(ring, ring[1:]):
            if (b > y) != (d > y) and x < (c - a) * (y - b) / (d - b) + a:
                inside = not inside
    return inside


def crossings(line, states, borders):
    if len(states) == 1:
        return []
    start, end = states
    rings, source = borders[start]
    other_rings, _ = borders[end]
    if not (contains(rings, line.points[0]) and contains(other_rings, line.points[-1])):
        raise ValueError(f"route endpoints are not in {start} then {end}")
    edges = []
    previous = 0
    was_inside = True
    for s in [*range(25, floor(line.length), 25), line.length]:
        inside = contains(rings, line.point(s))
        if was_inside != inside:
            lo, hi = previous, s
            while hi - lo > 0.1:
                middle = (lo + hi) / 2
                if contains(rings, line.point(middle)) == was_inside:
                    lo = middle
                else:
                    hi = middle
            edges.append((lo + hi) / 2)
        previous, was_inside = s, inside
    if len(edges) != 1 or not contains(other_rings, line.point(edges[0] + 40)):
        raise ValueError(f"expected one adjacent state crossing after {start}, got {edges}")
    s, = edges
    lon, lat = line.point(s)
    return [{"from": start, "to": end, "s_m": round(s, 3), "lat": round(lat, 8),
             "lon": round(lon, 8), "source": source}]


def trajectory(line, profile, stops, rng, noise):
    cruise, accelerate, brake, lateral = PROFILE[profile]
    cruise *= rng.uniform(0.87, 1.04)
    controls = {0: 0}
    if profile == "urban":
        controls = {0: rng.randint(3, 7)}
        for p in stops:
            result = line.project(p)
            if result and 60 < result[0] < line.length - 60:
                controls[round(result[0], 3)] = rng.randint(4, 11)

    positions = sorted(set(range(0, floor(line.length), 4)) | set(controls) | {line.length})
    speeds = []
    for s in positions:
        points = [line.point(s + offset) for offset in (-10, 0, 10)]
        first, second = heading(*points[:2]), heading(*points[1:])
        turn = radians(angle(first, second)) if 10 <= s <= line.length - 10 else 0
        radius = 10 / max(turn, 1e-5)
        speeds.append(min(cruise, sqrt(lateral * radius)))
    speeds[0] = 0 if profile == "urban" else min(7, cruise)
    for i, s in enumerate(positions[1:], 1):
        if s in controls:
            speeds[i] = 0
        speeds[i] = min(speeds[i], sqrt(speeds[i - 1] ** 2 + 2 * accelerate * (s - positions[i - 1])))
    for i in reversed(range(len(positions) - 1)):
        speeds[i] = min(speeds[i], sqrt(speeds[i + 1] ** 2 + 2 * brake * (positions[i + 1] - positions[i])))

    times = [0.0]
    samples = [(0.0, speeds[0])]
    for i, (s, speed) in enumerate(zip(positions, speeds)):
        if i:
            times.append(times[-1] + 2 * (s - positions[i - 1]) / (speed + speeds[i - 1]))
            samples.append((s, speed))
        if controls.get(s):
            times.append(times[-1] + controls[s])
            samples.append((s, speed))

    fixes = []
    ex = ey = 0.0
    for t in range(floor(times[-1]) + 1):
        i = min(bisect_right(times, t) - 1, len(times) - 2)
        s0, v0 = samples[i]
        _, v1 = samples[i + 1]
        dt = t - times[i]
        dv = (v1 - v0) / (times[i + 1] - times[i])
        s = s0 + (v0 + dv * dt / 2) * dt
        speed = max(0, v0 + dv * dt)
        lon, lat = line.point(s)
        course = heading(line.point(s - 1), line.point(s + 3))
        if noise:
            ex = 0.7 * ex + rng.gauss(0, 0.714 * noise)
            ey = 0.7 * ey + rng.gauss(0, 0.714 * noise)
            lon += degrees(ex / (EARTH * cos(radians(lat))))
            lat += degrees(ey / EARTH)
            course = (course + rng.gauss(0, 3 if speed >= 4 else 12)) % 360
        fixes.append({"t": t, "lat": round(lat, 8), "lon": round(lon, 8), "speed": round(speed, 4),
                      "course": round(course, 3) % 360, "hacc": max(5, noise * 2), "sacc": 0.6,
                      "age": 0, "s_m": round(s, 3)})
    return fixes


def curve_spans(line, db):
    x0, y0 = map(min, zip(*line.points))
    x1, y1 = map(max, zip(*line.points))
    rows = db.execute(
        "SELECT id,coordinates_json,surface FROM curves "
        "WHERE max_lat BETWEEN ? AND ? AND min_lat<=? AND max_lon>=? AND min_lon<=?",
        (y0 - 0.0004, y1 + 0.03, y1 + 0.0004, x0 - 0.0005, x1 + 0.0005),
    )
    spans = {}
    surfaces = {}
    for id_, raw, surface in rows:
        points = json.loads(raw)
        if len(points) < 2 or hypot(*metric(points[0], points[-1])) < 15:
            continue
        if any(line.project(p) is None for p in (points[0], points[-1])):
            continue
        # Project all vertices plus intermediate samples: crossings that touch only one point
        # and the opposite sides of nearby hairpins must not qualify as traversals.
        samples = [points[0]]
        for a, b in zip(points, points[1:]):
            n = max(1, int(hypot(*metric(a, b)) / 6) + 1)
            samples.extend([a[0] + (b[0] - a[0]) * i / n, a[1] + (b[1] - a[1]) * i / n]
                           for i in range(1, n + 1))
        projected = [line.project(p, unique=True) for p in samples]
        if any(p is None for p in projected):
            continue
        ss, gaps = zip(*projected)
        length = sum(hypot(*metric(a, b)) for a, b in zip(samples, samples[1:]))
        if not (0.75 * length <= abs(ss[-1] - ss[0]) <= 1.25 * length):
            continue
        if sum(gaps) / len(gaps) > 8 or max(gaps) > 14:
            continue
        ordered = ss if ss[0] < ss[-1] else ss[::-1]
        if any(b < a - 4 for a, b in zip(ordered, ordered[1:])):
            continue
        entry, exit_ = min(ss[0], ss[-1]), max(ss[0], ss[-1])
        if entry < 6 or exit_ > line.length - 6:
            continue
        spans[id_] = [{"entry_m": round(entry, 3), "exit_m": round(exit_, 3)}]
        surfaces[id_] = surface
    return spans, surfaces


def write_gpx(path, route_id, line, source):
    root = ET.Element("gpx", {"version": "1.1", "creator": "RydAR corpus_routes.py",
                              "xmlns": "http://www.topografix.com/GPX/1/1"})
    metadata = ET.SubElement(root, "metadata")
    ET.SubElement(metadata, "name").text = route_id
    ET.SubElement(metadata, "desc").text = source.get("attribution", source.get("provider"))
    for lon, lat in line.points:
        ET.SubElement(root, "wpt", {"lat": str(lat), "lon": str(lon)})
    ET.ElementTree(root).write(path, encoding="utf-8", xml_declaration=True)


def connect(path):
    return sqlite3.connect(path.resolve().as_uri() + "?mode=ro&immutable=1", uri=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--reference", type=Path)
    parser.add_argument("--arkansas", type=Path)
    parser.add_argument("--cache", type=Path)
    parser.add_argument("--bundle", type=Path, default=HERE / "corpus_route_geometry.json.gz")
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--seeds", type=Path, default=HERE / "corpus_route_seeds.json")
    parser.add_argument("--seed", type=int, default=23)
    parser.add_argument("--variants", type=int, default=1, help="pace variants per geometry and direction")
    parser.add_argument("--noise", type=float, default=0, help="horizontal noise sigma, m; default clean")
    parser.add_argument("--fetch", action="store_true", help="fetch missing pinned OSM geometry from OSRM")
    parser.add_argument("--gpx-only", action="store_true", help="export centerlines and clean warning expectations offline")
    parser.add_argument("--gpx-without-expectations", action="store_true",
                        help="export new or custom geometry before its clean expectations have been generated")
    parser.add_argument("--only", nargs="+", help="specific route seed IDs")
    args = parser.parse_args()
    if args.variants < 1 or not 0 <= args.noise <= 30:
        parser.error("require --variants >= 1 and 0 <= --noise <= 30")
    if not args.gpx_only and not (args.reference and args.arkansas):
        parser.error("provide --reference and --arkansas, or use --gpx-only")
    if args.fetch and not args.cache:
        parser.error("--fetch requires --cache to store retrieved inputs")
    if args.gpx_without_expectations and not args.gpx_only:
        parser.error("--gpx-without-expectations requires --gpx-only")
    if args.cache:
        args.cache.mkdir(parents=True, exist_ok=True)
    args.out.mkdir(parents=True, exist_ok=True)
    gpx = args.out / "gpx"
    gpx.mkdir(exist_ok=True)
    seeds = json.loads(args.seeds.read_text())
    bundle = json.loads(gzip.decompress(args.bundle.read_bytes())) if args.bundle.is_file() else {}
    road_bundle = bundle.get("roads", {})
    border_bundle = bundle.get("boundaries", {})
    routes = seeds["routes"]
    if args.only:
        unknown = set(args.only) - {r[0] for r in routes}
        if unknown:
            parser.error(f"unknown route seed IDs: {sorted(unknown)}")
        routes = [r for r in routes if r[0] in args.only]
    paths = []
    for seed in routes:
        name, states, scenario, profile, waypoints, _ = seed
        for direction in seed[-1]:
            reverse = direction == "reverse"
            path, stops, source = geometry(seed, args.cache, args.fetch, reverse, road_bundle)
            gpx_name = f"gpx/{name}-{direction}.gpx"
            write_gpx(args.out / gpx_name, f"{name}-{direction}", path, source)
            paths.append((name, direction, states[::-1] if reverse else states, scenario, profile,
                          path, stops, source, gpx_name))
    if args.gpx_only:
        if not args.gpx_without_expectations:
            pinned = json.loads((HERE / "corpus_expected_warnings.json").read_text())
            for *_, gpx_name in paths:
                path = args.out / gpx_name
                expected = sidecar(path, pinned)
                path.with_suffix(".warnings.json").write_text(json.dumps(expected, indent=2) + "\n")
        print(f"Exported {len(paths)} GPX routes to {gpx}")
        return

    catalog = []
    borders = {
        state: boundary(state, args.cache, args.fetch, seeds["boundaries"][state], border_bundle)
        for state in sorted({state for _, states, *_ in routes if len(states) > 1 for state in states})
    }
    with closing(connect(args.reference)) as national, closing(connect(args.arkansas)) as arkansas:
        partial = args.out / "routes.partial.jsonl"
        with partial.open("w") as output:
            for name, direction, states, scenario, profile, path, stops, source, gpx_name in paths:
                edges = crossings(path, states, borders)
                spans, surfaces = ({}, {}) if states == ["AR"] else curve_spans(path, national)
                if "AR" in states:
                    ar_spans, ar_surfaces = curve_spans(path, arkansas)
                    spans.update(ar_spans)
                    surfaces.update(ar_surfaces)
                for variant in range(args.variants):
                    rid = f"{name}-{direction}" + (f"-p{variant + 1}" if variant else "")
                    rng = random.Random(f"{args.seed}:{rid}")
                    fixes = trajectory(path, profile, stops, rng, args.noise)
                    traversed = {
                        cid: values for cid, values in sorted(spans.items())
                        if all(s["exit_m"] <= fixes[-1]["s_m"] for s in values)
                    }
                    row = {"id": rid, "state": states[0], "states": states,
                           "km": round(fixes[-1]["s_m"] / 1000, 6), "scenario": scenario,
                           "direction": direction, "profile": profile, "gpx": gpx_name,
                           "source": source, "crossings": edges, "target_curve_ids": list(traversed),
                           "curve_spans": traversed,
                           "curve_surfaces": {cid: surfaces[cid] for cid in traversed}}
                    output.write(json.dumps(row | {"fixes": fixes}, separators=(",", ":")) + "\n")
                    catalog.append(row | {"fix_count": len(fixes)})
                print(f"{name}-{direction}: {path.length / 1000:.2f} km, {len(spans)} aligned curves", flush=True)
        partial.replace(args.out / "routes.jsonl")
    manifest = {"schema_version": 1, "seed": args.seed, "noise_sigma_m": args.noise,
                "routes_file": "routes.jsonl", "routes": catalog}
    (args.out / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")


if __name__ == "__main__":
    main()
