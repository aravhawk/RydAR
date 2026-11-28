#!/usr/bin/env python3
"""Sensitivity sweep: shipped rmin radius vs the robust fit, on synthetic curves with known truth.

Reproduce (writes the "sensitivity" and "outliers" sections of docs/results/ws2-radius-accuracy.json):

    python3 tools/tests/sensitivity_eval.py            # full grid, about 15-25 minutes on 1 CPU
    python3 tools/tests/sensitivity_eval.py --quick    # small grid, under a minute (used by the tests)

Old estimator = what build_curves.py ships: chain_kappa -> stretches -> stretch_stats rmin, taken on the
detected stretch that overlaps the true arc the most. The detection threshold is max(600 ft, 1.5 R_true)
so that curves wider than 600 ft are still given an old-method estimate (this favours the old method:
production would not detect them at all). New estimators receive the same stretch plus 60 m of line on
each side (the builder hook, radius_fit.fit_stretch).

Speed error uses the app formula (radius_fit.advisory_speed_mph, mirrors Screening.swift), paved road,
tread unsure: spoken speed = floor(sqrt(15 * R_ft * (0.15 - 0.02))).
"""
from __future__ import annotations

import argparse
import dataclasses
import itertools
import json
import math
import sys
import time
import zlib
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))

import radius_fit as rf  # noqa: E402
from synthetic import curve_polyline  # noqa: E402

FT = rf.FT
RESULTS = HERE.parent.parent / "docs" / "results" / "ws2-radius-accuracy.json"

FULL = dict(radii=[15, 25, 40, 60, 100, 150, 250, 400, 600], sweeps=[30, 60, 90, 150], spacings=[5, 10, 20, 40],
            noises=[0.0, 0.5, 1.0, 2.0, 3.0], shapes=["arc", "clothoid"], trials=10)
QUICK = dict(radii=[40, 100, 250], sweeps=[60, 120], spacings=[10, 40], noises=[0.0, 1.0], shapes=["arc", "clothoid"], trials=4)
TUNE = dict(radii=[20, 35, 50, 80, 120, 200, 300, 500], sweeps=[45, 75, 120], spacings=[7, 15, 30], noises=[0.0, 0.7, 1.5, 2.5],
            shapes=["arc", "clothoid"], trials=6)
METHODS = ["rmin", "plateau", "lal", "fit_guarded", "fit_guarded_cons"]
CONS = dataclasses.replace(rf.GUARD, ratio_hi=1.5)
RAW_METHODS = ["rmin", "plateau", "lal"]


def old_rmin(xy, info):
    import build_curves as bc

    ck = bc.chain_kappa(xy)
    if ck is None:
        return None, None
    s = ck["s"]
    thr = max(600 * FT, 1.5 * info["radius_m"])
    best, ov = None, 0.0
    for i, j in bc.stretches(ck, thr):
        o = min(s[j], info["arc_s1"]) - max(s[i], info["arc_s0"])
        if o > ov:
            best, ov = (i, j), o
    if best is None:
        return None, None
    return bc.stretch_stats(ck, *best)["rmin"], (float(s[best[0]]), float(s[best[1]]))


def run_trial(R, sweep, spacing, noise, shape, rng):
    """Returns per-method radii plus the line-arc-line fit's own diagnostics (used by the guard)."""
    spiral = 0.0 if shape == "arc" else min(60.0, 0.5 * R)
    xy, info = curve_polyline(R, sweep, spacing, noise, rng, spiral_m=spiral)
    out = {}
    est, stretch = old_rmin(xy, info)
    out["rmin"] = est
    cum = np.r_[0, np.cumsum(np.hypot(*np.diff(xy, axis=0).T))]
    L = cum[-1]
    scale = L / cum[-1]
    for mode in ("plateau", "lal"):
        if stretch is None:
            out[mode] = None
            continue
        f = rf.fit_stretch(xy, cum * scale, stretch[0], stretch[1], mode=mode)
        out[mode] = None if f is None else f.radius_m
        if mode == "lal":
            out["lal_diag"] = None if f is None else dict(
                rms=f.rms_m, n=f.n_points, sweep=f.sweep_deg,
                bad="fit_degenerate_used_profile_radius" in f.flags or "lal_radius_capped" in f.flags)
    return out


def seed_for(*key):
    return zlib.crc32(repr(key).encode())


def metrics(rows):
    """rows: list of (R_true_m, est_m). Returns bias/MAE/MAPE/p95 in radius and in advisory mph."""
    if not rows:
        return dict(n=0)
    R = np.array([r[0] for r in rows])
    E = np.array([r[1] for r in rows])
    rel = (E - R) / R
    v_true = np.array([rf.advisory_speed_mph(r / FT) for r in R])
    v_est = np.array([rf.advisory_speed_mph(e / FT) for e in E])
    vc_true = np.array([rf.screening_range(r / FT, "paved")[0] for r in R])
    vc_est = np.array([rf.screening_range(e / FT, "paved")[0] for e in E])
    dv = v_est - v_true
    return dict(n=int(len(R)),
                bias_pct=float(np.mean(rel) * 100), median_signed_pct=float(np.median(rel) * 100),
                mae_m=float(np.mean(np.abs(E - R))), mape_pct=float(np.mean(np.abs(rel)) * 100),
                p95_abs_pct=float(np.percentile(np.abs(rel), 95)),
                speed_bias_mph=float(np.mean(dv)), speed_mae_mph=float(np.mean(np.abs(dv))),
                speed_p95_abs_mph=float(np.percentile(np.abs(dv), 95)),
                speed_continuous_mae_mph=float(np.mean(np.abs(vc_est - vc_true))),
                spoken_exact_pct=float(np.mean(dv == 0) * 100), spoken_within_2mph_pct=float(np.mean(np.abs(dv) <= 2) * 100),
                spoken_too_low_pct=float(np.mean(dv < 0) * 100))


def p95_fix(m):
    if m.get("n"):
        m["p95_abs_pct"] *= 100
    return m


def guarded(rec, params=None):
    """fit_guarded radius for a sweep record (None when the old detector or the fit gave nothing)."""
    d = rec.get("lal_diag")
    if rec["rmin"] is None or rec["lal"] is None or d is None:
        return None
    r, _ = rf.guard_radius(rec["lal"], rec["rmin"], d["rms"], d["n"], d["sweep"], d["bad"], params or rf.GUARD)
    return r


def sweep(cfg, seed_tag=""):
    recs = []
    t0 = time.time()
    cells = list(itertools.product(cfg["radii"], cfg["sweeps"], cfg["spacings"], cfg["noises"], cfg["shapes"]))
    for k, (R, sw, sp, nz, shape) in enumerate(cells):
        rng = np.random.default_rng(seed_for(seed_tag, R, sw, sp, nz, shape) if seed_tag else seed_for(R, sw, sp, nz, shape))
        for _ in range(1 if nz == 0 else cfg["trials"]):
            res = run_trial(R, sw, sp, nz, shape, rng)
            recs.append(dict(R=R, sweep=sw, spacing=sp, noise=nz, shape=shape, lal_diag=res.get("lal_diag"), **{m: res[m] for m in RAW_METHODS}))
        if (k + 1) % 50 == 0:
            print(f"  cell {k + 1}/{len(cells)} {time.time() - t0:.0f}s", flush=True)
    return recs


def summarize(recs):
    detected = [r for r in recs if r["rmin"] is not None]
    for r in detected:
        r["fit_guarded"] = guarded(r)
        r["fit_guarded_cons"] = guarded(r, CONS)
    out = dict(trials=len(recs), detected=len(detected), detect_rate=len(detected) / max(len(recs), 1), methods={}, slices={})
    def agg(sub):
        return {m: p95_fix(metrics([(r["R"], r[m]) for r in sub if r[m] is not None])) for m in METHODS}
    out["methods"] = agg(detected)
    slices = {
        "realistic (noise<=1 m, spacing<=20 m, R 40-250 m)": lambda r: r["noise"] <= 1.0 and r["spacing"] <= 20 and 40 <= r["R"] <= 250,
        "sparse GIS (spacing 40 m, noise<=1 m)": lambda r: r["spacing"] == 40 and r["noise"] <= 1.0,
        "noise 0": lambda r: r["noise"] == 0,
        "noise 3 m": lambda r: r["noise"] >= 3.0,
        "clothoid-arc-clothoid only": lambda r: r["shape"] == "clothoid",
        "pure arc only": lambda r: r["shape"] == "arc",
        "R < 50 m": lambda r: r["R"] < 50,
        "R 50-200 m": lambda r: 50 <= r["R"] <= 200,
        "R > 200 m": lambda r: r["R"] > 200,
        "production domain (R <= 600 ft = 183 m)": lambda r: r["R"] <= 600 * FT,
        "production domain, realistic (R 40-183 m, noise<=1 m, spacing<=20 m)": lambda r: 40 <= r["R"] <= 600 * FT and r["noise"] <= 1.0 and r["spacing"] <= 20,
    }
    for name, pred in slices.items():
        out["slices"][name] = agg([r for r in detected if pred(r)])
    for key in ("R", "noise", "spacing", "sweep", "shape"):
        out[f"by_{key}"] = {str(v): agg([r for r in detected if r[key] == v]) for v in sorted({r[key] for r in detected}, key=str)}
    return out


def outlier_experiment(trials=30):
    """Two gross spikes (25 m sideways) on a 10 m-spaced, 1 m-noise arc: how far does each estimator move?"""
    res = {}
    for R in (60, 150, 300):
        rows = {m: [] for m in ("rmin", "plateau", "plateau+ransac", "lal")}
        for t in range(trials):
            rng = np.random.default_rng(seed_for("out", R, t))
            xy, info = curve_polyline(R, 90, 10, 1.0, rng, spiral_m=0.0)
            n = len(xy)
            inside = np.where((np.cumsum(np.r_[0, np.hypot(*np.diff(xy, axis=0).T)]) > info["arc_s0"] + 10) &
                              (np.cumsum(np.r_[0, np.hypot(*np.diff(xy, axis=0).T)]) < info["arc_s1"] - 10))[0]
            if len(inside) < 4:
                continue
            for i in rng.choice(inside, 2, replace=False):
                xy[i] += rng.choice([-1, 1]) * 25.0 * np.array([0.0, 1.0])
            est, stretch = old_rmin(xy, info)
            if stretch is None:
                continue
            cum = np.r_[0, np.cumsum(np.hypot(*np.diff(xy, axis=0).T))]
            rows["rmin"].append((R, est))
            for name, kw in (("plateau", dict(mode="plateau")), ("plateau+ransac", dict(mode="plateau", ransac=True)), ("lal", dict(mode="lal"))):
                f = rf.fit_stretch(xy, cum, stretch[0], stretch[1], **kw)
                if f is not None:
                    rows[name].append((R, f.radius_m))
        res[str(R)] = {m: p95_fix(metrics(v)) for m, v in rows.items()}
    return res


def merge_json(section, payload, meta):
    RESULTS.parent.mkdir(parents=True, exist_ok=True)
    cur = json.loads(RESULTS.read_text()) if RESULTS.exists() else {}
    cur[section] = payload
    cur.setdefault("commands", {})[section] = meta
    RESULTS.write_text(json.dumps(cur, indent=1, sort_keys=True))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--quick", action="store_true")
    ap.add_argument("--no-write", action="store_true")
    a = ap.parse_args()
    cfg = QUICK if a.quick else FULL
    t0 = time.time()
    recs = sweep(cfg)
    summ = summarize(recs)
    summ["grid"] = cfg
    outl = outlier_experiment(8 if a.quick else 30)
    print(json.dumps({k: summ["methods"][k] for k in METHODS}, indent=1))
    print(json.dumps(outl, indent=1)[:1500])
    if not a.no_write:
        cmd = "python3 tools/tests/sensitivity_eval.py" + (" --quick" if a.quick else "")
        merge_json("sensitivity", summ, dict(command=cmd, seconds=round(time.time() - t0)))
        merge_json("outliers", outl, dict(command=cmd, seconds=round(time.time() - t0)))


if __name__ == "__main__":
    main()
