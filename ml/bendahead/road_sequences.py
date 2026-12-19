"""Travel-order road sequences, 80 m before curve entry to 80 m after exit, from RydAR's curve records.

The app stores each curve's own polyline, not the road between curves. Curve ids
are `<fips>-<zone>-<index>`, and indexes run along a road chain (tools/rydu/README.md),
so consecutive curves of one chain can be stitched. The gap between two stored
curves is road the builder found gentler than its 600 ft threshold. It is filled
with a cubic Hermite curve that leaves curve A on A's exit heading and joins curve B
on B's entry heading, so a join never makes a kink (a kink would look like a sharp
bend). Every output says how much of its window is filled, and how much is missing
because the chain ends.

    python -m bendahead.road_sequences --sqlite ios/RydAR/curves.sqlite --out ml/data/bendahead/ar_sequences.jsonl.gz
    replay export-lines --rydu us_exact.rydu | gzip > us_lines.tsv.gz      # tools/replay, the app's own RYDU reader
    python -m bendahead.road_sequences --export-lines us_lines.tsv.gz --out ml/data/bendahead/us_sequences --no-points

The output feeds `BendAheadRanker` / `export.bend_scores`. It ranks only: nothing here
changes a curve, a radius, an advisory speed, or a warning.
"""

from __future__ import annotations

import argparse
import gzip
import json
import math
from collections import Counter, defaultdict
from pathlib import Path

from . import geometry as g

WINDOW_M = 80.0
MAX_GAP_M = 400.0
"""Curves further apart than this along a chain are not stitched (the road may leave the chain)."""
FILL_STEP_M = 2.0
EARTH_M = 6_371_008.8


def to_local(lonlat, lon0, lat0):
    c = math.cos(math.radians(lat0))
    return [(math.radians(lo - lon0) * EARTH_M * c, math.radians(la - lat0) * EARTH_M) for lo, la in lonlat]


def _heading(a, b):
    return math.atan2(b[1] - a[1], b[0] - a[0])


def _end_heading(pts, at_start):
    """Tangent heading at the first or last vertex, from the circle through the end three vertices.

    A chord over the last few meters of a tight curve lags the true tangent by half
    the arc it spans (about 0.25 rad over 10 m of a 20 m radius), and that error
    becomes a false kink at the join. The circle's tangent removes it.
    """
    seq = pts if at_start else list(reversed(pts))
    if len(seq) < 3:
        h = _heading(seq[0], seq[1])
    else:
        p0, p1, p2 = seq[0], seq[1], seq[2]
        h01, h12 = _heading(p0, p1), _heading(p1, p2)
        turn = g.wrap_angle(h12 - h01)
        d01, d12 = math.dist(p0, p1), math.dist(p1, p2)
        # On a circle, the chord p0->p1 lags the tangent at p0 by half its own subtended angle.
        # The two chords together span `turn` radians; split it by chord length.
        half = turn * d01 / (d01 + d12) if d01 + d12 > 0 else 0.0
        h = h01 - half
    return h if at_start else h + math.pi


def hermite_fill(p0, h0, p1, h1, step=FILL_STEP_M):
    """Points strictly between p0 and p1, leaving p0 on heading h0 and arriving at p1 on heading h1."""
    d = math.dist(p0, p1)
    if d < 1e-6:
        return []
    m0 = (d * math.cos(h0), d * math.sin(h0))
    m1 = (d * math.cos(h1), d * math.sin(h1))
    n = max(1, int(d / step))
    out = []
    for i in range(1, n):
        t = i / n
        a, b, c, e = 2 * t**3 - 3 * t**2 + 1, t**3 - 2 * t**2 + t, -2 * t**3 + 3 * t**2, t**3 - t**2
        out.append((a * p0[0] + b * m0[0] + c * p1[0] + e * m1[0], a * p0[1] + b * m0[1] + c * p1[1] + e * m1[1]))
    return out


def parse_id(cid):
    parts = cid.split("-")
    if len(parts) != 3:
        return None
    try:
        return parts[0], int(parts[1]), int(parts[2])
    except ValueError:
        return None


REPO = Path(__file__).resolve().parents[2]


def read_sqlite(path):
    """All stored curves. Every curve's geometry helps stitching; only canWarn curves get a sequence
    (tools/compact/rydc.can_warn, the port of canWarn(on:)), which is what the published counts count."""
    import sqlite3
    import sys
    sys.path.insert(0, str(REPO / "tools" / "compact"))
    from rydc import can_warn

    db = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    db.row_factory = sqlite3.Row
    for r in db.execute("SELECT * FROM curves"):
        yield r["id"], r["road_name"] or "", json.loads(r["coordinates_json"]), can_warn(dict(r))


def read_export_lines(path):
    """tools/rydu/export_records.py lines: fips zone index chain county name paved radius_code defl marker radius_exact x0 y0 ..."""
    opener = gzip.open if str(path).endswith(".gz") else open
    with opener(path, "rt") as f:
        for line in f:
            if line.startswith("RYDU-EXPORT"):
                continue
            p = line.rstrip("\n").split("\t")
            xy = [int(v) for v in p[11:]]
            coords = [(xy[i] / 1e5, xy[i + 1] / 1e5) for i in range(0, len(xy) - 1, 2)]
            yield f"{p[0]}-{p[1]}-{p[2]}", p[5], coords, True  # RYDU holds only curves the app can warn from


def chains(records):
    """Group curves by (fips, zone) and road name, ordered by index."""
    out = defaultdict(list)
    for cid, road, coords, warn in records:
        key = parse_id(cid)
        if key is None or len(coords) < 2:
            continue
        out[(key[0], key[1], road)].append((key[2], cid, coords, warn))
    for v in out.values():
        v.sort()
    return out


def _cum(pts):
    s = [0.0]
    for a, b in zip(pts, pts[1:]):
        s.append(s[-1] + math.dist(a, b))
    return s


def build_runs(curves, lon0, lat0, max_gap=MAX_GAP_M):
    """Split one chain into stitched runs. Each run: points, per-point kind, and curve spans.

    kind is "curve" (stored geometry) or "fill" (Hermite between curves).
    """
    runs, cur = [], None
    for _, cid, coords, warn in curves:
        pts = to_local(coords, lon0, lat0)
        if cur is not None:
            last = cur["pts"][-1]
            gap = math.dist(last, pts[0])
            back = math.dist(last, pts[-1])
            if back < gap:  # stored the other way round (about 1 in 1,000 pairs)
                pts = pts[::-1]
                gap = back
            if gap > max_gap:
                runs.append(cur)
                cur = None
        if cur is None:
            cur = {"pts": list(pts), "kind": ["curve"] * len(pts), "spans": [(cid, 0, len(pts) - 1, warn)]}
            continue
        # Drop leading vertices of the next curve that sit at or behind the current end (overlapping records);
        # keeping them would make the road double back, which reads as a hairpin.
        h_end = _end_heading(cur["pts"], False)
        last = cur["pts"][-1]
        lead = 0
        while lead < len(pts) - 1 and (pts[lead][0] - last[0]) * math.cos(h_end) + (pts[lead][1] - last[1]) * math.sin(h_end) <= 0.5:
            lead += 1
        if lead:
            pts = pts[lead:]
        if len(pts) < 2:
            n0 = len(cur["pts"]) - 1
            cur["spans"].append((cid, max(0, n0 - 1), n0, warn))
            continue
        fill = hermite_fill(last, h_end, pts[0], _end_heading(pts, True))
        cur["pts"] += fill
        cur["kind"] += ["fill"] * len(fill)
        start = len(cur["pts"])
        cur["pts"] += pts
        cur["kind"] += ["curve"] * len(pts)
        cur["spans"].append((cid, start, len(cur["pts"]) - 1, warn))
    if cur is not None:
        runs.append(cur)
    return runs


def _window(pts, kind, s, s_entry, s_exit, window=WINDOW_M):
    """Vertices from s_entry - window to s_exit + window, and what is filled or missing."""
    lo, hi = s_entry - window, s_exit + window
    keep = [i for i, v in enumerate(s) if lo <= v <= hi]
    seg_pts = [pts[i] for i in keep]
    filled = 0.0
    for a, b in zip(keep, keep[1:]):
        if kind[a] == "fill" or kind[b] == "fill":
            filled += s[b] - s[a]
    return seg_pts, {
        "known_before_m": round(min(window, s_entry - s[0]), 1),
        "known_after_m": round(min(window, s[-1] - s_exit), 1),
        "filled_m": round(filled, 1),
    }


def sequences_for_run(run):
    """Both travel directions for every curve in a stitched run."""
    pts, kind = run["pts"], run["kind"]
    s = _cum(pts)
    for direction in ("forward", "reverse"):
        if direction == "reverse":
            pts_d, kind_d = pts[::-1], kind[::-1]
            n = len(pts) - 1
            spans = [(cid, n - b, n - a, w) for cid, a, b, w in run["spans"]]
            s_d = _cum(pts_d)
        else:
            pts_d, kind_d, spans, s_d = pts, kind, run["spans"], s
        for cid, a, b, warn in spans:
            if not warn:
                continue
            seg, info = _window(pts_d, kind_d, s_d, s_d[a], s_d[b])
            entry_offset = s_d[a] - max(s_d[0], s_d[a] - WINDOW_M)
            yield {"curve_id": cid, "direction": direction, "points_m": [[round(x, 2), round(y, 2)] for x, y in seg],
                   "entry_m": round(entry_offset, 2), "curve_length_m": round(s_d[b] - s_d[a], 2), **info}


def match_bend(seq, nets=None):
    """The BendAhead bend that overlaps the stored curve, with its profile (and score if nets are given)."""
    rp, _ = g.resample([tuple(p) for p in seq["points_m"]], g.STEP_M)
    kappa = g.signed_curvature(rp)
    lo, hi = seq["entry_m"], seq["entry_m"] + seq["curve_length_m"]
    best = None
    for b in g.detect_bends(kappa):
        overlap = min(hi, b.end * g.STEP_M) - max(lo, b.start * g.STEP_M)
        if overlap > 0 and (best is None or overlap > best[0]):
            best = (overlap, b)
    if best is None:
        return None
    b = best[1]
    out = {"entry_index": b.start, "min_radius_m": round(b.min_radius_m, 2), "deflection_deg": round(b.deflection_deg, 1),
           "profile": [round(v, 5) for v in g.profile(kappa, b.start, b.sign)]}
    if nets:
        preds = [n.predict(out["profile"]) for n in nets]
        out["score"] = sum(p[0] for p in preds) / len(preds)
    return out


def _process(chain_items, out_path, with_points, with_bends):
    stats = Counter()
    filled, before, after = [], [], []
    with gzip.open(out_path, "wt") as f:
        for (fips, zone, road), curves in chain_items:
            lon0, lat0 = curves[0][2][0]
            for run in build_runs(curves, lon0, lat0):
                stats["runs"] += 1
                for seq in sequences_for_run(run):
                    stats["sequences"] += 1
                    stats["full_window"] += seq["known_before_m"] >= WINDOW_M - 0.5 and seq["known_after_m"] >= WINDOW_M - 0.5
                    stats["approach_full"] += seq["known_before_m"] >= WINDOW_M - 0.5
                    stats["no_fill"] += seq["filled_m"] == 0
                    filled.append(seq["filled_m"])
                    before.append(seq["known_before_m"])
                    after.append(seq["known_after_m"])
                    if with_bends:
                        bend = match_bend(seq)
                        stats["bend_matched"] += bend is not None
                        seq["bend"] = bend
                    if not with_points:
                        seq.pop("points_m")
                    f.write(json.dumps(seq, separators=(",", ":")) + "\n")
    return stats, filled, before, after


def _q(xs, p):
    xs = sorted(xs)
    return xs[min(len(xs) - 1, int(p * (len(xs) - 1)))] if xs else None


def summarize(stats, filled, before, after):
    n = stats["sequences"]
    return {**dict(stats), "curves": n // 2,
            "share_full_window": round(stats["full_window"] / n, 4) if n else None,
            "share_approach_full": round(stats["approach_full"] / n, 4) if n else None,
            "share_bend_matched": round(stats["bend_matched"] / n, 4) if n and "bend_matched" in stats else None,
            "filled_m_p50": _q(filled, 0.5), "filled_m_p90": _q(filled, 0.9),
            "known_before_m_p10": _q(before, 0.1), "known_before_m_p50": _q(before, 0.5),
            "known_after_m_p10": _q(after, 0.1)}


def export(records, out: Path, with_points=True, with_bends=True):
    out.parent.mkdir(parents=True, exist_ok=True)
    stats, filled, before, after = _process(sorted(chains(records).items()), out, with_points, with_bends)
    summary = summarize(stats, filled, before, after)
    Path(str(out).replace(".jsonl.gz", "") + ".summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    return summary


def _state_job(args):
    path, out, with_points, with_bends = args
    stats, filled, before, after = _process(sorted(chains(read_export_lines(path)).items()), out, with_points, with_bends)
    return Path(path).name, stats, filled, before, after


def export_states(lines_path: Path, out_dir: Path, workers=8, with_points=False, with_bends=True):
    """National run: split export lines by state FIPS (chains never cross a county), then one process per state."""
    out_dir.mkdir(parents=True, exist_ok=True)
    split_dir = out_dir / "by_state"
    split_dir.mkdir(exist_ok=True)
    handles = {}
    opener = gzip.open if str(lines_path).endswith(".gz") else open
    with opener(lines_path, "rt") as f:
        for line in f:
            if line.startswith("RYDU-EXPORT"):
                continue
            st = line.split("\t", 1)[0][:2]
            if st not in handles:
                handles[st] = open(split_dir / f"{st}.tsv", "w")
            handles[st].write(line)
    for h in handles.values():
        h.close()
    from multiprocessing import Pool
    jobs = [(split_dir / f"{st}.tsv", out_dir / f"{st}.jsonl.gz", with_points, with_bends) for st in sorted(handles)]
    total, F, B, A, per_state = Counter(), [], [], [], {}
    with Pool(workers) as pool:
        for name, stats, filled, before, after in pool.imap_unordered(_state_job, sorted(jobs, key=lambda j: -j[0].stat().st_size)):
            per_state[name.split(".")[0]] = summarize(stats, filled, before, after)
            total.update(stats)
            F += filled
            B += before
            A += after
    for j in jobs:
        j[0].unlink()
    split_dir.rmdir()
    summary = {"total": summarize(total, F, B, A), "by_state_fips": dict(sorted(per_state.items()))}
    (out_dir / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    return summary


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    src = ap.add_mutually_exclusive_group(required=True)
    src.add_argument("--sqlite", type=Path, help="a curves.sqlite in the Contracts/curve.sql schema")
    src.add_argument("--export-lines", type=Path, help="RYDU export lines (`replay export-lines`), optionally .gz; --out is a directory")
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--workers", type=int, default=8)
    ap.add_argument("--no-points", action="store_true", help="omit the polylines (keep only window and bend summaries)")
    ap.add_argument("--no-bends", action="store_true", help="skip BendAhead bend matching (faster)")
    a = ap.parse_args(argv)
    if a.sqlite:
        print(json.dumps(export(read_sqlite(a.sqlite), a.out, not a.no_points, not a.no_bends), indent=2))
    else:
        print(json.dumps(export_states(a.export_lines, a.out, a.workers, not a.no_points, not a.no_bends)["total"], indent=2))


if __name__ == "__main__":
    main()
