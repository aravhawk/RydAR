"""Turn scenarios into bend-pass examples: geometry features, label, slice metadata.

One example is one vehicle passing one bend. Features come only from the map
centerline in travel order (`features.profile`, `features.scalars`). The
trajectory decides which lanes the vehicle drove and supplies the label; it
never feeds a feature. Speeds, lead vehicles, and stops are kept under `meta`
for failure analysis only.

    python -m bendahead.extract --av2-root /data/av2/motion-forecasting \
        --out ml/data/bendahead/examples --workers 8
"""

from __future__ import annotations

import argparse
import json
import math
from collections import Counter, defaultdict
from pathlib import Path

from . import geometry as g
from .split import manifest, partition_for_city, write_jsonl

VEHICLE_TYPES = {"vehicle"}
TRACK_CATEGORIES = {1, 2, 3}  # AV2 UNSCORED, SCORED, FOCAL (see split_manifest.json "tracks"); fragments (0) are dropped

MATCH_MAX_M = 2.5
MATCH_MAX_HEADING_DEG = 45.0
PROJECT_MAX_M = 3.5
EXTEND_M = 100.0
LEAD_AHEAD_M = 30.0
LEAD_LATERAL_M = 2.0
SPEED_SMOOTH = 5  # samples (0.5 s at 10 Hz)
GRID_M = 5.0
DEDUPE_APEX_M = 10.0


class _Grid:
    def __init__(self, cell=GRID_M):
        self.cell = cell
        self.cells = defaultdict(list)

    def key(self, x, y):
        return (math.floor(x / self.cell), math.floor(y / self.cell))

    def add(self, x, y, item):
        self.cells[self.key(x, y)].append(item)

    def near(self, x, y):
        cx, cy = self.key(x, y)
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                yield from self.cells.get((cx + dx, cy + dy), ())


def _lane_index(lanes):
    grid = _Grid()
    for lid, lane in lanes.items():
        pts, _ = g.resample(lane["centerline"], 1.0)
        hd = g.segment_headings(pts)
        for i, p in enumerate(pts):
            grid.add(p[0], p[1], (lid, p[0], p[1], hd[min(i, len(hd) - 1)] if hd else 0.0))
    return grid


def _track_headings(tr):
    n = len(tr["x"])
    out = []
    for i in range(n):
        if math.hypot(tr["vx"][i], tr["vy"][i]) > 0.5:
            out.append(math.atan2(tr["vy"][i], tr["vx"][i]))
        else:
            a, b = max(0, i - 3), min(n - 1, i + 3)
            dx, dy = tr["x"][b] - tr["x"][a], tr["y"][b] - tr["y"][a]
            out.append(math.atan2(dy, dx) if math.hypot(dx, dy) > 0.3 else None)
    return out


def match_lanes(tr, grid):
    """Lane id per track sample (None when nothing fits), with hysteresis."""
    out, prev = [], None
    lim = math.radians(MATCH_MAX_HEADING_DEG)
    for x, y, h in zip(tr["x"], tr["y"], _track_headings(tr)):
        best, best_d = None, MATCH_MAX_M
        for lid, px, py, ph in grid.near(x, y):
            if h is not None and abs(g.wrap_angle(ph - h)) > lim:
                continue
            d = math.hypot(px - x, py - y) - (0.5 if lid == prev else 0.0)
            if d < best_d:
                best, best_d = lid, d
        out.append(best)
        if best is not None:
            prev = best
    return out


def _connect(a, b, lanes, depth=3):
    """Shortest successor path a -> ... -> b (excluding a), or None."""
    frontier = [(a, [])]
    seen = {a}
    for _ in range(depth):
        nxt = []
        for node, path in frontier:
            for s in lanes.get(node, {}).get("successors", []):
                if s == b:
                    return path + [b]
                if s not in seen and s in lanes:
                    seen.add(s)
                    nxt.append((s, path + [s]))
        frontier = nxt
    return None


def lane_chains(seq, lanes):
    """Connected lane chains in travel order. A lane change or a gap starts a new chain."""
    ids = []
    for lid in seq:
        if lid is not None and (not ids or ids[-1] != lid):
            ids.append(lid)
    chains, cur = [], []
    for lid in ids:
        if not cur:
            cur = [lid]
            continue
        link = _connect(cur[-1], lid, lanes)
        if link is None:
            chains.append(cur)
            cur = [lid]
        else:
            cur.extend(link)
    if cur:
        chains.append(cur)
    return chains


def _end_heading(pts, at_start):
    if len(pts) < 2:
        return 0.0
    a, b = (pts[0], pts[1]) if at_start else (pts[-2], pts[-1])
    return math.atan2(b[1] - a[1], b[0] - a[0])


def extend_chain(chain, lanes):
    """Add road before and after by the straightest predecessor/successor.

    This is a geometric rule, so the added road does not depend on how fast the
    vehicle drove. Returns (chain, forks) where forks counts guessed junctions.
    """
    chain = list(chain)
    forks = 0
    added = 0.0
    while added < EXTEND_M:
        first = lanes[chain[0]]
        opts = [p for p in first["predecessors"] if p in lanes and p not in chain]
        if not opts:
            break
        forks += len(opts) > 1
        h0 = _end_heading(first["centerline"], True)
        pick = min(opts, key=lambda p: (abs(g.wrap_angle(_end_heading(lanes[p]["centerline"], False) - h0)), p))
        chain.insert(0, pick)
        added += g.polyline_length(lanes[pick]["centerline"])
    added = 0.0
    while added < EXTEND_M:
        last = lanes[chain[-1]]
        opts = [s for s in last["successors"] if s in lanes and s not in chain]
        if not opts:
            break
        forks += len(opts) > 1
        h1 = _end_heading(last["centerline"], False)
        pick = min(opts, key=lambda s: (abs(g.wrap_angle(_end_heading(lanes[s]["centerline"], True) - h1)), s))
        chain.append(pick)
        added += g.polyline_length(lanes[pick]["centerline"])
    return chain, forks


def chain_polyline(chain, lanes):
    pts, tags = [], []
    for lid in chain:
        for p in lanes[lid]["centerline"]:
            if pts and math.dist(pts[-1], p) < 1e-3:
                continue
            pts.append(p)
            tags.append(lid)
    return pts, tags


class _Path:
    def __init__(self, pts):
        self.pts = pts
        self.grid = _Grid()
        for i, p in enumerate(pts):
            self.grid.add(p[0], p[1], i)

    def project(self, x, y, max_m=PROJECT_MAX_M):
        best, best_d = None, max_m
        for i in self.grid.near(x, y):
            d = math.hypot(self.pts[i][0] - x, self.pts[i][1] - y)
            if d < best_d:
                best, best_d = i, d
        return best, best_d


def smooth(values, k=SPEED_SMOOTH):
    h = k // 2
    return [sum(values[max(0, i - h) : i + h + 1]) / len(values[max(0, i - h) : i + h + 1]) for i in range(len(values))]


def largest_drop(speeds):
    """(drop, i_peak, i_low): the largest v[i] - v[j] with i <= j."""
    best = (0.0, 0, 0)
    peak_i = 0
    for j, v in enumerate(speeds):
        if v > speeds[peak_i]:
            peak_i = j
        d = speeds[peak_i] - v
        if d > best[0]:
            best = (d, peak_i, j)
    return best


def label_pass(s_list, v_list, s_entry, cfg):
    """Label one approach from samples in time order. Returns None when not usable."""
    win = cfg["window_before_entry_m"]
    i_entry = next((i for i, s in enumerate(s_list) if s is not None and s >= s_entry), None)
    if i_entry is None:
        return None, "never_reached_entry"
    before = [s for s in s_list[: i_entry + 1] if s is not None]
    if not before or min(before) > s_entry - cfg["min_observed_before_entry_m"]:
        return None, "short_approach"
    idx = [i for i in range(i_entry + 1) if s_list[i] is not None and s_list[i] >= s_entry - win]
    sp = [v_list[i] for i in idx]
    if max(sp) < cfg["exclude_if_window_max_speed_below_mps"]:
        return None, "stationary"
    drop, ip, il = largest_drop(sp)
    y = int(drop >= cfg["slowdown_mps"])
    onset = None
    if y:
        k = next(k for k in range(ip, il + 1) if sp[k] <= sp[ip] - 1.0)
        onset = max(0.0, s_entry - s_list[idx[k]])
    return {
        "y": y, "drop_mps": drop, "onset_m": onset, "idx": idx, "i_entry": i_entry,
        "v_start": sp[0], "v_min": min(sp),
    }, None


def extract_scenario(scn, cfg=None):
    cfg = cfg or manifest()["label"]
    lanes = scn["lanes"]
    counts = Counter()
    if not lanes:
        counts["no_map"] += 1
        return [], counts
    grid = _lane_index(lanes)
    by_time = defaultdict(list)
    for tid, tr in scn["tracks"].items():
        for t, x, y in zip(tr["t"], tr["x"], tr["y"]):
            by_time[t].append((tid, x, y))
    out = []
    for tid, tr in sorted(scn["tracks"].items()):
        if tr["type"] not in VEHICLE_TYPES or tr["category"] not in TRACK_CATEGORIES or len(tr["t"]) < 30:
            continue
        speeds = smooth([math.hypot(a, b) for a, b in zip(tr["vx"], tr["vy"])])
        if max(speeds) < cfg["exclude_if_window_max_speed_below_mps"]:
            counts["tracks_parked"] += 1  # every window of this track would be excluded as stationary
            continue
        counts["tracks"] += 1
        seq = match_lanes(tr, grid)
        taken = []  # apexes already labeled for this track: two lane chains can hold the same bend
        for chain in lane_chains(seq, lanes):
            full, forks = extend_chain(chain, lanes)
            pts, tags = chain_polyline(full, lanes)
            if len(pts) < 2:
                continue
            rpts, rtags = g.resample(pts, g.STEP_M, tags)
            kappa = g.signed_curvature(rpts)
            bends = g.detect_bends(kappa)
            if not bends:
                continue
            path = _Path(rpts)
            s_list = []
            chain_set = set(chain)
            for x, y, lid in zip(tr["x"], tr["y"], seq):
                if lid not in chain_set:
                    s_list.append(None)
                    continue
                i, _ = path.project(x, y)
                s_list.append(None if i is None else i * g.STEP_M)
            for bi, bend in enumerate(bends):
                counts["bend_candidates"] += 1
                s_entry = bend.start * g.STEP_M
                lab, why = label_pass(s_list, speeds, s_entry, cfg)
                if lab is None:
                    counts[f"skip_{why}"] += 1
                    continue
                apex_lane = rtags[bend.apex]
                apex = rpts[bend.apex]
                if any(math.dist(apex, q) <= DEDUPE_APEX_M for q in taken):
                    counts["skip_same_bend_other_chain"] += 1
                    continue
                taken.append(apex)
                lead = 0
                for i in lab["idx"]:
                    s_self = s_list[i]
                    for oid, ox, oy in by_time.get(tr["t"][i], ()):
                        if oid == tid:
                            continue
                        j, d = path.project(ox, oy, LEAD_LATERAL_M)
                        if j is not None and 0 < j * g.STEP_M - s_self <= LEAD_AHEAD_M:
                            lead += 1
                            break
                nxt = bends[bi + 1] if bi + 1 < len(bends) else None
                reversal = bool(nxt and nxt.sign != bend.sign and (nxt.start - bend.end) * g.STEP_M <= 40)
                out.append({
                    "example_id": f"{scn['scenario_id']}:{tid}:{apex_lane}:{bend.start}",
                    "scenario_id": scn["scenario_id"],
                    "city": scn["city"],
                    "bend_key": f"{scn['city']}:{apex_lane}",
                    "apex_x": round(apex[0], 2),
                    "apex_y": round(apex[1], 2),
                    "features": {
                        "profile": [round(v, 5) for v in g.profile(kappa, bend.start, bend.sign)],
                        "profile_order_free": [round(v, 5) for v in g.order_free_profile(kappa, bend)],
                        "scalars": {k: round(v, 4) for k, v in g.bend_scalars(kappa, bend).items()},
                    },
                    "label": {"slowdown": lab["y"], "drop_mps": round(lab["drop_mps"], 3),
                              "onset_m": None if lab["onset_m"] is None else round(lab["onset_m"], 2)},
                    "meta": {
                        "track_id": tid,
                        "focal": tr["category"] == 3,
                        "in_intersection": bool(lanes[apex_lane]["is_intersection"]),
                        "stopped": lab["v_min"] < 0.5,
                        "lead_frac": round(lead / max(1, len(lab["idx"])), 3),
                        "reversal_after": reversal,
                        "forks_guessed": forks,
                        "road_before_m": round(s_entry, 1),
                        "road_after_m": round((len(rpts) - 1 - bend.start) * g.STEP_M, 1),
                        "v_start_mps": round(lab["v_start"], 2),
                    },
                })
                counts["examples"] += 1  # labels are not tallied here: the summary covers sealed cities too
    return out, counts


def _work(d):
    from .av2_io import load_scenario
    try:
        scn = load_scenario(d)
    except Exception as e:  # a broken download should not stop the run
        return None, [], Counter({f"load_error:{type(e).__name__}": 1})
    rows, c = extract_scenario(scn)
    return scn["city"], rows, c


def merge(shards, out: Path):
    """Combine shard outputs (each a full examples dir) into one, sorted by example id."""
    from .split import read_jsonl
    rows_by_city, counts, scenarios = defaultdict(list), Counter(), 0
    seen = set()
    for sh in shards:
        sh = Path(sh)
        summ = json.loads((sh / "extract_summary.json").read_text())
        scenarios += summ["scenarios"]
        counts.update(summ["counts"])
        for f in sorted(sh.glob("*/*.jsonl.gz")):
            for r in read_jsonl(f):
                if r["example_id"] in seen:
                    raise RuntimeError(f"duplicate example {r['example_id']} in the shard outputs")
                seen.add(r["example_id"])
                rows_by_city[r["city"]].append(r)
    write_examples(out, rows_by_city, counts, scenarios)


def main(argv=None):
    import sys
    argv = sys.argv[1:] if argv is None else argv
    if argv and argv[0] == "merge":
        ap = argparse.ArgumentParser(prog="bendahead.extract merge")
        ap.add_argument("shards", nargs="+", type=Path)
        ap.add_argument("--out", type=Path, required=True)
        a = ap.parse_args(argv[1:])
        return merge(a.shards, a.out)
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--av2-root", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--splits", default="train,val")
    ap.add_argument("--workers", type=int, default=1)
    ap.add_argument("--limit", type=int, default=0, help="first N scenarios only, for a dry run")
    a = ap.parse_args(argv)
    try:
        import pyarrow.parquet  # noqa: F401  (checked here so a missing install is not counted as broken scenarios)
    except ImportError:
        raise SystemExit("extract needs pyarrow: python -m pip install pyarrow") from None
    from .av2_io import scenario_dirs

    dirs = list(scenario_dirs(a.av2_root, tuple(a.splits.split(","))))
    if a.limit:
        dirs = dirs[: a.limit]
    rows_by_city, counts = defaultdict(list), Counter()
    if a.workers > 1:
        from multiprocessing import Pool
        with Pool(a.workers) as pool:
            results = pool.imap(_work, dirs, chunksize=16)
            for city, rows, c in results:
                counts.update(c)
                if city:
                    rows_by_city[city].extend(rows)
    else:
        for d in dirs:
            city, rows, c = _work(d)
            counts.update(c)
            if city:
                rows_by_city[city].extend(rows)
    write_examples(a.out, rows_by_city, counts, scenarios=len(dirs))


def write_examples(out: Path, rows_by_city, counts, scenarios):
    Path(out).mkdir(parents=True, exist_ok=True)
    for city, rows in rows_by_city.items():
        part = partition_for_city(city)
        rows.sort(key=lambda r: r["example_id"])
        write_jsonl(Path(out) / part / f"{city}.jsonl.gz", rows)
    summary = {"scenarios": scenarios, "counts": dict(sorted(counts.items())),
               "examples_by_city": {c: len(r) for c, r in sorted(rows_by_city.items())}}
    (Path(out) / "extract_summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
