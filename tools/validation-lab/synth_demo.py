#!/usr/bin/env python3
"""Synthetic-geometry replay demo for the website's /validation-lab page.

  python3 tools/validation-lab/synth_demo.py --ref BIN --cand BIN [--work DIR] [--check]

Everything here is invented by deterministic math. No map, road database, GPX file or real location is read:
  * three quarter-circle bends of 70, 120 and 180 ft radius and one straight road, each placed at its own
    artificial spot in open ocean (well apart, so nothing else is in the engine's search radius);
  * a NEW scratch SQLite file with the curve table the app reads and four SYN-* rows (bends only);
  * fixed driving profiles (clean, GPS noise, drifting GPS with heading jitter, dropouts, reverse direction),
    seeded from sha256(seed | episode id).
Both pinned engine builds (lab-harness binaries made by build_arm.sh from clean worktrees, unmodified engine
sources) replay identical fixes with `--store sqlite`, twice each. The run must be identical across builds and
reruns, or nothing is written.

Writes web/public/lab/demo-v1.json: relative metres only (in a synthetic local frame), anonymous
scenario slugs, role names instead of curve IDs, and the engine's cue text. No latitude, longitude or IDs.
--check rebuilds and runs everything and fails if the committed file differs.
"""
import argparse, hashlib, json, math, os, random, sqlite3, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "web/public/lab/demo-v1.json")
SCHEMA = "rydar-validation-lab/synthetic-demo-v1"
SEED = 1
M_LAT = 111_320.0
FT = 0.3048

# Artificial anchors in the open Pacific, about 11 km apart. They exist only to give the engine coordinates.
ANCHOR = (0.25, -160.0)
SPACING_DEG = 0.1
BENDS = [  # key, radius ft, approach speed m/s, turn
    ("a", 70, 22.0, "right"),
    ("b", 120, 24.0, "left"),
    ("c", 180, 26.0, "right"),
]
PROFILES = ["clean", "gauss", "corr", "dropout", "reverse"]
RUNUP_M, EXIT_M = 650.0, 220.0

CURVES_DDL = """CREATE TABLE curves (
  id TEXT PRIMARY KEY, county TEXT NOT NULL, road_name TEXT, surface TEXT NOT NULL, radius_ft REAL NOT NULL,
  deflection_deg REAL, length_m REAL, rd_class TEXT, rd_design TEXT, turn_dir TEXT,
  closed_loop INTEGER NOT NULL DEFAULT 0, quality_flags TEXT NOT NULL DEFAULT '', osm_maxspeed TEXT,
  lat REAL NOT NULL, lon REAL NOT NULL, min_lat REAL NOT NULL, max_lat REAL NOT NULL,
  min_lon REAL NOT NULL, max_lon REAL NOT NULL, coordinates_json TEXT NOT NULL);
CREATE INDEX curves_bbox ON curves (min_lat, max_lat, min_lon, max_lon);"""


def anchor(k):
    return (ANCHOR[0] + k * SPACING_DEG, ANCHOR[1])


def to_ll(x, y, a):
    return (a[0] + y / M_LAT, a[1] + x / (M_LAT * math.cos(math.radians(a[0]))))


def arc(radius_m, turn):
    """Quarter circle starting at (0, 0) heading north, vertices about every 2 m."""
    n = max(12, int(math.pi / 2 * radius_m / 2))
    sign = 1 if turn == "right" else -1
    return [(sign * (radius_m - radius_m * math.cos(k / n * math.pi / 2)), radius_m * math.sin(k / n * math.pi / 2)) for k in range(n + 1)]


def path_for(bend_xy):
    """Straight run-up south of the bend, the bend, a straight exit along its last tangent."""
    (xa, ya), (xb, yb) = bend_xy[-2], bend_xy[-1]
    d = math.hypot(xb - xa, yb - ya)
    end = (xb + (xb - xa) / d * EXIT_M, yb + (yb - ya) / d * EXIT_M)
    return [(0.0, -RUNUP_M)] + bend_xy + [end]


def rng_for(eid):
    return random.Random(int.from_bytes(hashlib.sha256(f"{SEED}|{eid}".encode()).digest()[:8], "big"))


def drive(path, speed, profile, rng, entry_s, bend_len):
    """One fix per second along the path. Returns fixes (x, y, v, course, t), true positions, distance to entry."""
    c = [0.0]
    for (ax, ay), (bx, by) in zip(path, path[1:]):
        c.append(c[-1] + math.hypot(bx - ax, by - ay))
    out, s, t, seg, ex, ey, hd, gap = [], 0.0, 0.0, 0, 0.0, 0.0, 0.0, 0
    while s <= c[-1]:
        while seg < len(path) - 2 and c[seg + 1] < s:
            seg += 1
        (ax, ay), (bx, by) = path[seg], path[seg + 1]
        f = (s - c[seg]) / max(c[seg + 1] - c[seg], 1e-9)
        tx, ty = ax + (bx - ax) * f, ay + (by - ay) * f
        course = (math.degrees(math.atan2(bx - ax, by - ay)) + 360) % 360
        x, y, keep = tx, ty, True
        if profile == "gauss":
            x += max(-8, min(8, rng.gauss(0, 3))); y += max(-8, min(8, rng.gauss(0, 3)))
        elif profile == "corr":
            ex = 0.95 * ex + rng.gauss(0, 1.56); ey = 0.95 * ey + rng.gauss(0, 1.56); hd = 0.7 * hd + rng.gauss(0, 7.1)
            x += ex; y += ey; course = (course + hd) % 360
        elif profile == "dropout":
            if gap > 0:
                gap -= 1; keep = False
            elif rng.random() < 0.06:
                gap = rng.randint(1, 5) - 1; keep = False
        if keep:
            out.append({"x": x, "y": y, "tx": tx, "ty": ty, "v": speed, "course": course, "t": t,
                        "to_entry": entry_s - s, "in_bend": entry_s <= s <= entry_s + bend_len})
        s += speed; t += 1.0
    return out


def episodes():
    """(slug, title, profile, kind, anchor index, path, bend xy or None, radius ft, speed, fixes)."""
    eps = []
    for k, (key, rft, v, turn) in enumerate(BENDS):
        bend = arc(rft * FT, turn)
        for p in PROFILES:
            slug = f"bend-{key}-{p}"
            path = path_for(bend)
            if p == "reverse":
                path = path[::-1]
            cum = [0.0]
            for (ax, ay), (bx, by) in zip(path, path[1:]):
                cum.append(cum[-1] + math.hypot(bx - ax, by - ay))
            entry_s, bend_len = cum[1], cum[-2] - cum[1]
            fx = drive(path, v, "clean" if p == "reverse" else p, rng_for(slug), entry_s, bend_len)
            eps.append((slug, p, "bend", k, path, bend, rft, v, fx))
    k = len(BENDS)
    straight = [(0.0, 0.0), (0.0, 1600.0)]
    for p in ("clean", "gauss"):
        slug = f"straight-{p}"
        eps.append((slug, p, "straight", k, straight, None, None, 25.0, drive(straight, 25.0, p, rng_for(slug), 1e9, 0)))
    return eps


def build_store(path):
    con = sqlite3.connect(path)
    con.executescript(CURVES_DDL)
    for k, (key, rft, v, turn) in enumerate(BENDS):
        a = anchor(k)
        ll = [to_ll(x, y, a) for x, y in arc(rft * FT, turn)]
        lats, lons = [p[0] for p in ll], [p[1] for p in ll]
        con.execute("INSERT INTO curves VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)", (
            f"SYN-{key.upper()}-R{rft:03d}", "SYN", "Synthetic bend", "paved", float(rft), 90.0, math.pi / 2 * rft * FT,
            "Local", "Single Carriageway", turn[0].upper(), 0, "", None, sum(lats) / len(lats), sum(lons) / len(lons),
            min(lats), max(lats), min(lons), max(lons), json.dumps([[round(lo, 7), round(la, 7)] for la, lo in ll])))
    con.commit(); con.close()


def run_arm(binary, store, episodes_path, out, scratch):
    subprocess.run([binary, "--store", "sqlite", "--sqlite", store, "--episodes", episodes_path, "--out", out,
                    "--scratch", scratch], check=True, capture_output=True)
    return hashlib.sha256(open(out, "rb").read()).hexdigest()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ref", required=True); ap.add_argument("--cand", required=True)
    ap.add_argument("--work", default=tempfile.mkdtemp(prefix="rydar-demo-"))
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    os.makedirs(a.work, exist_ok=True)
    store = os.path.join(a.work, "synthetic-curves.sqlite")
    if os.path.exists(store):
        os.remove(store)
    build_store(store)
    eps = episodes()
    epath = os.path.join(a.work, "episodes.jsonl")
    with open(epath, "w") as f:
        for slug, p, kind, k, path, bend, rft, v, fx in eps:
            an = anchor(k)
            rows = [[*(round(c, 9) for c in to_ll(q["x"], q["y"], an)), q["v"], round(q["course"], 3), q["t"]] for q in fx]
            f.write(json.dumps({"id": slug, "fixes": rows}, separators=(",", ":")) + "\n")
    hashes = {}
    for arm, binary in (("ref", a.ref), ("cand", a.cand)):
        for rep in (1, 2):
            hashes[f"{arm}-{rep}"] = run_arm(binary, store, epath, os.path.join(a.work, f"{arm}-{rep}.jsonl"), os.path.join(a.work, "scratch"))
    if len(set(hashes.values())) != 1:
        raise SystemExit(f"BLOCKER: outputs differ across builds or reruns: {hashes}")
    res = {json.loads(l)["id"]: json.loads(l) for l in open(os.path.join(a.work, "cand-1.jsonl"))}
    role = lambda cid: None if cid is None else "bend" if cid.startswith("SYN-") else "other"
    r1 = lambda v: round(v, 1) + 0.0
    scenarios = []
    for slug, p, kind, k, path, bend, rft, v, fx in eps:
        r = res[slug]
        cues = [{"fix": c["fix"], "t": c["t"], "line": c["line"], "curves": [role(i) for i in c["curves"]]} for c in r["cues"]]
        scenarios.append({
            "slug": slug, "kind": kind, "profile": p, "radius_ft": rft, "base_speed_mps": v,
            "road": [[r1(x), r1(y)] for x, y in path],
            "curves": [{"role": "target", "radius_ft": rft, "eligible": True, "line": [[r1(x), r1(y)] for x, y in bend]}] if bend else [],
            "fixes": [{"t": q["t"], "v": q["v"], "course": round(q["course"], 1), "gps": [r1(q["x"]), r1(q["y"])], "true": [r1(q["tx"]), r1(q["ty"])],
                       "to_entry_m": r1(q["to_entry"]) if kind == "bend" else None, "in_curve": q["in_bend"],
                       "matched": role(row[0]), "dist_m": row[1], "spoke": row[3]} for q, row in zip(fx, r["fixes"])],
            "cues": cues,
        })
    doc = {"schema": SCHEMA, "geometry": "synthetic: quarter-circle bends and a straight road generated by tools/validation-lab/synth_demo.py",
           "engine": "the real RydAR warning engine, two pinned builds, identical output; cue text only, no audio",
           "builds": {"ref": "a9086bf556146c132175d6be822bd8a03828044c", "cand": "298a5075c07bbf8537f087c65cc6a74dc869bfe5"},
           "engine_output_sha256": hashes["cand-1"], "episodes_sha256": hashlib.sha256(open(epath, "rb").read()).hexdigest(),
           "units": "metres east/north in a synthetic local frame; t in seconds; v in m/s", "scenarios": scenarios}
    text = json.dumps(doc, separators=(",", ":"), sort_keys=True) + "\n"
    summary = {s["slug"]: [(c["fix"], c["line"]) for c in s["cues"]] for s in scenarios}
    if a.check:
        ok = open(OUT).read() == text
        print("demo matches committed file" if ok else "demo DIFFERS from committed file")
        sys.exit(0 if ok else 1)
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    open(OUT, "w").write(text)
    print(json.dumps({"hashes": hashes, "bytes": len(text), "sha256": hashlib.sha256(text.encode()).hexdigest(), "cues": summary}, indent=1))


if __name__ == "__main__":
    main()
