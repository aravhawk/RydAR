#!/usr/bin/env python3
"""Run the shipped radius (rmin, stored as radius_ft) and the robust fit on every curve in curves.sqlite.

Reproduce (merges the "real_data" section into docs/results/ws2-radius-accuracy.json):

    python3 tools/tests/real_data_compare.py ios/RydAR/curves.sqlite              # all curves
    python3 tools/tests/real_data_compare.py ios/RydAR/curves.sqlite --sample 5000  # random subset

Caveat, stated plainly: curves.sqlite stores only the detected stretch (the part below 600 ft after the old
smoothing), resampled every 5 m and rounded to 5 decimals of lat/lon (about 1 m). The fit therefore sees no
straight lead-in/lead-out, and about 1 m of quantisation noise. Running the fit inside the builder
(build_arkansas.py --radius-method fit) sees 60 m of line around each stretch instead.
There is no ground truth here; this measures how often and how much the two methods disagree, not which is right.
"""
from __future__ import annotations

import argparse
import json
import math
import sqlite3
import sys
import time
from multiprocessing import Pool
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))

import radius_fit as rf  # noqa: E402
from sensitivity_eval import merge_json  # noqa: E402

FT = rf.FT


def to_local_m(coords):
    a = np.asarray(coords, float)
    lat0 = math.radians(a[:, 1].mean())
    x = (a[:, 0] - a[0, 0]) * 111_320.0 * math.cos(lat0)
    y = (a[:, 1] - a[0, 1]) * 110_540.0
    return np.c_[x, y]


def work(row):
    cid, surface, radius_ft, coords_json = row
    xy = to_local_m(json.loads(coords_json))
    f = rf.estimate_radius(xy, mode="lal") if len(xy) >= 4 else None
    if f is None or "fit_degenerate_used_profile_radius" in f.flags:
        return cid, surface, radius_ft, None, None
    return cid, surface, radius_ft, f.radius_ft, ",".join(f.flags)


def pct(a, q):
    return float(np.percentile(a, q))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("db")
    ap.add_argument("--sample", type=int, default=0)
    ap.add_argument("--seed", type=int, default=7)
    ap.add_argument("--procs", type=int, default=1)
    ap.add_argument("--no-write", action="store_true")
    a = ap.parse_args()
    t0 = time.time()
    con = sqlite3.connect(a.db)
    rows = con.execute("select id, surface, radius_ft, coordinates_json from curves").fetchall()
    total = len(rows)
    if a.sample and a.sample < total:
        rng = np.random.default_rng(a.seed)
        rows = [rows[i] for i in sorted(rng.choice(total, a.sample, replace=False))]
    if a.procs > 1:
        with Pool(a.procs) as pool:
            res = pool.map(work, rows, chunksize=200)
    else:
        res = [work(r) for r in rows]
    ok = [r for r in res if r[3] is not None]
    old = np.array([r[2] for r in ok])
    new = np.array([r[3] for r in ok])
    surf = [rf.road_surface(r[1]) for r in ok]
    v_old = np.array([rf.advisory_speed_mph(o, s) for o, s in zip(old, surf)])
    v_new = np.array([rf.advisory_speed_mph(n, s) for n, s in zip(new, surf)])
    ratio = new / old
    dv = v_new - v_old
    out = dict(
        curves_in_db=total, curves_evaluated=len(rows), fit_ok=len(ok), fit_failed_or_degenerate=len(rows) - len(ok),
        radius_ratio_fit_over_old=dict(p05=pct(ratio, 5), p25=pct(ratio, 25), median=pct(ratio, 50), p75=pct(ratio, 75),
                                       p95=pct(ratio, 95), mean=float(ratio.mean())),
        radius_diff_ft=dict(median=float(np.median(new - old)), mean=float((new - old).mean()), p05=pct(new - old, 5), p95=pct(new - old, 95)),
        fit_larger_pct=float((ratio > 1.0).mean() * 100), fit_larger_by_10pct_or_more_pct=float((ratio >= 1.1).mean() * 100),
        fit_smaller_by_10pct_or_more_pct=float((ratio <= 0.9).mean() * 100),
        spoken_speed_changed=int((dv != 0).sum()), spoken_speed_changed_pct=float((dv != 0).mean() * 100),
        spoken_speed_raised=int((dv > 0).sum()), spoken_speed_lowered=int((dv < 0).sum()),
        spoken_speed_change_mph=dict(mean=float(dv.mean()), median=float(np.median(dv)), p05=pct(dv, 5), p95=pct(dv, 95),
                                     max_raise=int(dv.max()), max_drop=int(dv.min())),
        spoken_speed_changed_by_5mph_or_more=int((np.abs(dv) >= 5).sum()),
        radius_histogram_ratio={f"{lo:.1f}-{hi:.1f}": int(((ratio >= lo) & (ratio < hi)).sum())
                               for lo, hi in [(0, 0.7), (0.7, 0.9), (0.9, 1.0), (1.0, 1.1), (1.1, 1.3), (1.3, 1.6), (1.6, 2.5), (2.5, 1e9)]},
        by_surface={s: dict(n=int(sum(1 for x in surf if x == s)),
                            changed_pct=float((dv[[x == s for x in surf]] != 0).mean() * 100),
                            median_ratio=float(np.median(ratio[[x == s for x in surf]])))
                    for s in ("paved", "unpaved") if any(x == s for x in surf)},
        spoken_speed_old_vs_new_median_mph=dict(old=float(np.median(v_old)), new=float(np.median(v_new))),
    )
    print(json.dumps(out, indent=1))
    if not a.no_write:
        cmd = f"python3 tools/tests/real_data_compare.py ios/RydAR/curves.sqlite" + (f" --sample {a.sample} --seed {a.seed}" if a.sample else "")
        merge_json("real_data", out, dict(command=cmd, seconds=round(time.time() - t0)))


if __name__ == "__main__":
    main()
