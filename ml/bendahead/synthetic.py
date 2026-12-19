"""A synthetic world in the same shape as AV2 scenarios, for smoke tests only.

Its drivers slow before entry when the first 15 m of the bend is tight, so
order matters here by construction. A model winning on this data says the
pipeline works. It says nothing about real drivers.

    python -m bendahead.synthetic --out /tmp/bendahead-synth/examples
"""

from __future__ import annotations

import argparse
import math
import random
from collections import Counter, defaultdict
from pathlib import Path

from .extract import extract_scenario, write_examples

CITIES = ["austin", "detroit", "miami", "palo-alto", "pittsburgh", "washington-dc"]
SHAPES = ("opens_up", "tightens_late", "gentle", "constant", "gentle", "gentle", "gentle", "gentle", "gentle", "gentle")
ORDER_ONLY = ("opens_up", "tightens_late")
"""Two shapes with the same radii in opposite order: only order can separate them."""


def _curvature_plan(shape, rng):
    tight = 1 / rng.uniform(18, 35)
    loose = 1 / rng.uniform(90, 140)
    if shape == "tightens_late":
        return [(25.0, loose), (30.0, tight)]
    if shape == "opens_up":
        return [(30.0, tight), (25.0, loose)]
    if shape == "constant":
        return [(40.0, 1 / rng.uniform(50, 80))]
    return [(45.0, loose)]


def _road(shape, rng, sign):
    """(points, entry_s) for 120 m straight, the bend, 100 m straight; step 0.5 m."""
    plan = [(120.0, 0.0)] + [(l, sign * k) for l, k in _curvature_plan(shape, rng)] + [(100.0, 0.0)]
    x = y = th = 0.0
    pts, ks = [(0.0, 0.0)], []
    for length, k in plan:
        for _ in range(int(length / 0.5)):
            th += k * 0.5
            x += 0.5 * math.cos(th)
            y += 0.5 * math.sin(th)
            pts.append((x, y))
            ks.append(k)
    return pts, ks, 120.0


def _transform(pts, ox, oy, rot):
    c, s = math.cos(rot), math.sin(rot)
    return [(ox + c * x - s * y, oy + s * x + c * y) for x, y in pts]


def _drive(pts, ks, entry_s, rng):
    """Speeds along the road for one driver, sampled at 10 Hz for 11 s."""
    v0 = rng.uniform(9, 14)
    early = [abs(k) for i, k in enumerate(ks) if entry_s <= i * 0.5 <= entry_s + 15]
    k_early = max(early) if early else 0.0
    a_lat = rng.uniform(2.2, 3.0)
    vt = v0
    if k_early > 0 and v0 * v0 * k_early > a_lat:
        vt = math.sqrt(a_lat / k_early)
    decel = rng.uniform(1.2, 2.0)
    onset = entry_s - ((v0 * v0 - vt * vt) / (2 * decel) + rng.uniform(2, 8))
    s = max(0.0, entry_s - v0 * rng.uniform(6.0, 7.5))
    v = v0
    out = []
    for t in range(110):
        out.append((t, s, v))
        target = vt if s >= onset else v0
        if v > target:
            v = max(target, v - decel * 0.1)
        s += v * 0.1
    return out


def _point_at(pts, s):
    i = min(len(pts) - 2, int(s / 0.5))
    (x0, y0), (x1, y1) = pts[i], pts[i + 1]
    return x0, y0, math.atan2(y1 - y0, x1 - x0)


def make_world(seed=0, bends_per_city=150, passes_per_bend=4, shapes=SHAPES):
    rng = random.Random(seed)
    scenarios = []
    for ci, city in enumerate(CITIES):
        for b in range(bends_per_city):
            shape = shapes[b % len(shapes)]
            sign = rng.choice((-1, 1))
            pts, ks, entry_s = _road(shape, rng, sign)
            ox, oy, rot = (b % 15) * 700.0, (b // 15) * 700.0, rng.uniform(-math.pi, math.pi)
            world = _transform(pts, ox, oy, rot)
            lanes, n_per = {}, 60  # 30 m lanes
            ids = [f"{ci}{b:03d}{j:02d}" for j in range((len(world) - 1) // n_per + 1)]
            for j, lid in enumerate(ids):
                seg = world[j * n_per : min(len(world), (j + 1) * n_per + 1)]
                if len(seg) < 2:
                    continue
                lanes[lid] = {"centerline": seg, "successors": [ids[j + 1]] if j + 1 < len(ids) else [],
                              "predecessors": [ids[j - 1]] if j else [], "is_intersection": False}
            lanes = {k: v for k, v in lanes.items() if len(v["centerline"]) >= 2}
            for p in range(passes_per_bend):
                drv = _drive(world, ks, entry_s, rng)
                tr = {"type": "vehicle", "category": 3, "t": [], "x": [], "y": [], "vx": [], "vy": []}
                for t, s, v in drv:
                    if s >= (len(world) - 2) * 0.5:
                        break
                    x, y, h = _point_at(world, s)
                    tr["t"].append(t)
                    tr["x"].append(x + rng.gauss(0, 0.2))
                    tr["y"].append(y + rng.gauss(0, 0.2))
                    tr["vx"].append(v * math.cos(h))
                    tr["vy"].append(v * math.sin(h))
                scenarios.append({"scenario_id": f"synth-{city}-{b:03d}-{p}", "city": city,
                                  "tracks": {"veh": tr}, "lanes": lanes})
    return scenarios


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("--bends-per-city", type=int, default=150)
    ap.add_argument("--passes-per-bend", type=int, default=4)
    ap.add_argument("--order-only", action="store_true", help="only the two mirror-image shapes")
    a = ap.parse_args(argv)
    rows_by_city, counts = defaultdict(list), Counter()
    world = make_world(a.seed, a.bends_per_city, a.passes_per_bend, ORDER_ONLY if a.order_only else SHAPES)
    for scn in world:
        rows, c = extract_scenario(scn)
        counts.update(c)
        rows_by_city[scn["city"]].extend(rows)
    write_examples(a.out, rows_by_city, counts, scenarios=len(world))


if __name__ == "__main__":
    main()
