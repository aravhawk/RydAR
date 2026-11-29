#!/usr/bin/env python3
"""Run the shipped radius (rmin, stored as radius_ft) against the robust fit and the guarded fit on curves.sqlite.

Reproduce:

    python3 tools/tests/real_data_compare.py ios/RydAR/curves.sqlite                    # all curves, "fit" only, ~30 min
    python3 tools/tests/real_data_compare.py ios/RydAR/curves.sqlite --stratified 20000  # 20k curves, fit + fit_guarded

Caveat, stated plainly: curves.sqlite stores only the detected stretch (the part below 600 ft after the old
smoothing), resampled every 5 m and rounded to 5 decimals of lat/lon (about 1 m). The fit therefore sees no
straight lead-in/lead-out, and about 1 m of quantisation noise. Running the fit inside the builder
(build_arkansas.py --radius-method fit) sees 60 m of line around each stretch instead.
There is no ground truth here; this measures how often and how much the methods disagree, not which is right.
--stratified draws N/10 curves from each decile of the shipped radius (seeded) and reports population-weighted
change rates alongside the raw sample ones.
"""
from __future__ import annotations

import argparse
import dataclasses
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
TUNED = rf.GUARD_TUNED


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
    rmin_m = radius_ft * FT
    if f is None:
        return cid, surface, radius_ft, None, None, None, None
    bad = "fit_degenerate_used_profile_radius" in f.flags or "lal_radius_capped" in f.flags
    g, why = rf.guard_radius(f.radius_m, rmin_m, f.rms_m, f.n_points, f.sweep_deg, bad, rf.GUARD)
    gc, _ = rf.guard_radius(f.radius_m, rmin_m, f.rms_m, f.n_points, f.sweep_deg, bad, TUNED)
    return cid, surface, radius_ft, (None if bad else f.radius_ft), g / FT, gc / FT, why


def pct(a, q):
    return float(np.percentile(a, q))


def stats(old, new, surf, weights=None):
    """old, new: radius_ft arrays. Speeds use the app formula by surface."""
    v_old = np.array([rf.advisory_speed_mph(o, s) for o, s in zip(old, surf)])
    v_new = np.array([rf.advisory_speed_mph(n, s) for n, s in zip(new, surf)])
    ratio = new / old
    dv = v_new - v_old
    w = np.ones(len(dv)) if weights is None else weights
    wsum = w.sum()
    out = dict(
        n=int(len(old)),
        radius_ratio_new_over_old=dict(p05=pct(ratio, 5), p25=pct(ratio, 25), median=pct(ratio, 50), p75=pct(ratio, 75), p95=pct(ratio, 95),
                                      min=float(ratio.min()), max=float(ratio.max()), mean=float(ratio.mean())),
        radius_diff_ft=dict(median=float(np.median(new - old)), mean=float((new - old).mean()), p05=pct(new - old, 5), p95=pct(new - old, 95)),
        new_larger_pct=float((ratio > 1.0).mean() * 100), new_exactly_equal_pct=float((np.abs(ratio - 1) < 1e-9).mean() * 100),
        spoken_speed_changed=int((dv != 0).sum()), spoken_speed_changed_pct=float((dv != 0).mean() * 100),
        spoken_speed_changed_pct_population_weighted=float((w * (dv != 0)).sum() / wsum * 100),
        spoken_speed_raised=int((dv > 0).sum()), spoken_speed_lowered=int((dv < 0).sum()),
        spoken_speed_change_mph=dict(mean=float(dv.mean()), median=float(np.median(dv)), p05=pct(dv, 5), p95=pct(dv, 95),
                                     max_raise=int(dv.max()), max_drop=int(dv.min())),
        spoken_speed_changed_by_5mph_or_more=int((np.abs(dv) >= 5).sum()),
        spoken_speed_changed_by_10mph_or_more=int((np.abs(dv) >= 10).sum()),
        max_spoken_speed_new_mph=int(v_new.max()), max_spoken_speed_old_mph=int(v_old.max()),
        radius_histogram_ratio={f"{lo:.1f}-{hi:.1f}": int(((ratio >= lo) & (ratio < hi)).sum())
                               for lo, hi in [(0, 0.7), (0.7, 0.9), (0.9, 1.0), (1.0, 1.1), (1.1, 1.3), (1.3, 1.6), (1.6, 2.5), (2.5, 1e9)]},
        by_surface={s: dict(n=int(sum(1 for x in surf if x == s)),
                            changed_pct=float((dv[[x == s for x in surf]] != 0).mean() * 100),
                            median_ratio=float(np.median(ratio[[x == s for x in surf]])))
                    for s in ("paved", "unpaved") if any(x == s for x in surf)},
        spoken_speed_old_vs_new_median_mph=dict(old=float(np.median(v_old)), new=float(np.median(v_new))),
    )
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("db")
    ap.add_argument("--sample", type=int, default=0)
    ap.add_argument("--stratified", type=int, default=0)
    ap.add_argument("--full", action="store_true", help="all curves, with fit, fit_guarded and fit_guarded_tuned (section real_data_full)")
    ap.add_argument("--seed", type=int, default=7)
    ap.add_argument("--procs", type=int, default=1)
    ap.add_argument("--no-write", action="store_true")
    a = ap.parse_args()
    t0 = time.time()
    con = sqlite3.connect(a.db)
    rows = con.execute("select id, surface, radius_ft, coordinates_json from curves").fetchall()
    total = len(rows)
    weight_by_id = None
    if a.stratified:
        rng = np.random.default_rng(a.seed)
        rad = np.array([r[2] for r in rows])
        edges = np.quantile(rad, np.linspace(0, 1, 11))
        bins = np.clip(np.searchsorted(edges, rad, side="right") - 1, 0, 9)
        picked, weight_by_id = [], {}
        for b in range(10):
            idx = np.where(bins == b)[0]
            take = rng.choice(idx, min(len(idx), a.stratified // 10), replace=False)
            for i in take:
                picked.append(rows[i])
                weight_by_id[rows[i][0]] = len(idx) / len(take)
        rows = picked
    elif a.sample and a.sample < total:
        rng = np.random.default_rng(a.seed)
        rows = [rows[i] for i in sorted(rng.choice(total, a.sample, replace=False))]
    if a.procs > 1:
        with Pool(a.procs) as pool:
            res = pool.map(work, rows, chunksize=200)
    else:
        res = [work(r) for r in rows]
    ok = [r for r in res if r[4] is not None]
    old = np.array([r[2] for r in ok])
    surf = [rf.road_surface(r[1]) for r in ok]
    w = None if weight_by_id is None else np.array([weight_by_id[r[0]] for r in ok])
    common = dict(curves_in_db=total, curves_evaluated=len(rows), usable=len(ok), unusable=len(rows) - len(ok))
    if a.stratified or a.full:
        fit_ok = [r for r in ok if r[3] is not None]
        old_f = np.array([r[2] for r in fit_ok])
        surf_f = [rf.road_surface(r[1]) for r in fit_ok]
        w_f = None if weight_by_id is None else np.array([weight_by_id[r[0]] for r in fit_ok])
        reasons = {}
        for r in ok:
            reasons[r[6]] = reasons.get(r[6], 0) + 1
        out = dict(common, sampling=(f"stratified by decile of shipped radius_ft, {a.stratified // 10} per decile, seed {a.seed}" if a.stratified else "all curves"),
                   fit=stats(old_f, np.array([r[3] for r in fit_ok]), surf_f, w_f),
                   fit_guarded=stats(old, np.array([r[4] for r in ok]), surf, w),
                   fit_guarded_tuned=stats(old, np.array([r[5] for r in ok]), surf, w),
                   guard_reasons=reasons)
        section = "real_data_stratified" if a.stratified else "real_data_full"
    else:
        fit_ok = [r for r in ok if r[3] is not None]
        o = np.array([r[2] for r in fit_ok])
        s_ = [rf.road_surface(r[1]) for r in fit_ok]
        st = stats(o, np.array([r[3] for r in fit_ok]), s_)
        out = dict(common, curves_in_db=total, curves_evaluated=len(rows), fit_ok=len(fit_ok), fit_failed_or_degenerate=len(rows) - len(fit_ok),
                   radius_ratio_fit_over_old=st["radius_ratio_new_over_old"], radius_diff_ft=st["radius_diff_ft"], fit_larger_pct=st["new_larger_pct"],
                   fit_larger_by_10pct_or_more_pct=float((np.array([r[3] for r in fit_ok]) / o >= 1.1).mean() * 100),
                   fit_smaller_by_10pct_or_more_pct=float((np.array([r[3] for r in fit_ok]) / o <= 0.9).mean() * 100),
                   **{k: st[k] for k in ("spoken_speed_changed", "spoken_speed_changed_pct", "spoken_speed_raised", "spoken_speed_lowered",
                                         "spoken_speed_change_mph", "spoken_speed_changed_by_5mph_or_more", "radius_histogram_ratio", "by_surface",
                                         "spoken_speed_old_vs_new_median_mph")})
        section = "real_data"
    print(json.dumps(out, indent=1))
    if not a.no_write:
        cmd = "python3 tools/tests/real_data_compare.py ios/RydAR/curves.sqlite" + (f" --stratified {a.stratified} --seed {a.seed}" if a.stratified else (" --full" if a.full else f" --sample {a.sample} --seed {a.seed}" if a.sample else ""))
        merge_json(section, out, dict(command=cmd, seconds=round(time.time() - t0)))


if __name__ == "__main__":
    main()
