#!/usr/bin/env python3
"""Validate curve radius estimators against real posted advisory speeds from New Zealand crash records.

Ground truth: the Waka Kotahi NZTA Crash Analysis System (CAS), column advisorySpeed (km/h), the advisory speed
posted on the curve where the crash happened, with the crash location (NZTM). Obtained from Kaggle dataset
maryamrahmani/crash-analysis-system-cas-data-new-zealand (CC BY 4.0), file Crash_Analysis_System_(CAS)_data_may_2026.csv
(not committed, 256 MB; download with the Kaggle CLI or MCP). Road geometry: OpenStreetMap (ODbL) via Overpass.

    python3 tools/advisory_validation/nz_cas_validation.py CAS.csv --sites 400 --cache ~/.capy/work/ws2/nz_cache

Pipeline per site: pick the OSM way nearest the crash point (preferring the way whose name or ref matches the crash
road), merge connected ways of that road, resample and detect curve stretches with the builder's own code
(build_curves.chain_kappa / stretches / stretch_stats, threshold 1700 ft so NZ highway curves are included), take the stretch
nearest the crash point, then compute the shipped rmin radius, the robust fit, and the guarded fit; convert each to the app's spoken
speed (radius_fit.advisory_speed_mph) and compare to the posted advisory in mph.

Limits: the crash point is somewhere on or near the curve, not at its apex; one posted advisory can cover a reverse curve; OSM
geometry is volunteer-traced; NZ advisory speeds come from ball-bank surveys, not from RydAR's conservative formula
(e = -0.02, wet friction), so a constant offset below the posted value is expected. Compare methods against each other on the same sites.
"""
from __future__ import annotations

import argparse
import dataclasses
import hashlib
import json
import math
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

import numpy as np
import pandas as pd
from pyproj import Transformer
from shapely.geometry import LineString, Point
from shapely.ops import linemerge

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE.parent / "tests"))

import build_curves as bc  # noqa: E402
import radius_fit as rf  # noqa: E402

FT = rf.FT
OVERPASS = "https://overpass-api.de/api/interpreter"
UA = "rydar-advisory-validation/0.1 (https://github.com/aravhawk/rydar)"
HIGHWAYS = "motorway|trunk|primary|secondary|tertiary|unclassified|residential|motorway_link|trunk_link|primary_link|secondary_link|tertiary_link"
CONS = dataclasses.replace(rf.GUARD, ratio_hi=1.5)
KMH_PER_MPH = 1.609344
TO_NZTM = Transformer.from_crs(4326, 2193, always_xy=True)
FROM_NZTM = Transformer.from_crs(2193, 4326, always_xy=True)


def load_sites(csv_path, n, seed, cell_m=150.0):
    cols = ["X", "Y", "advisorySpeed", "roadSurface", "speedLimit", "urban", "crashLocation1", "intersection"]
    df = pd.read_csv(csv_path, usecols=cols)
    df = df[df.advisorySpeed.notna() & (df.urban == "Open") & df.X.notna()]
    df = df[df.intersection.isna() | (df.intersection == "")]
    df["cell"] = list(zip((df.X // cell_m).astype(int), (df.Y // cell_m).astype(int), df.advisorySpeed, df.crashLocation1))
    sites = df.drop_duplicates("cell").drop(columns=["cell"])
    total = len(sites)
    sites = sites.sample(n=min(n, total), random_state=seed).reset_index(drop=True)
    return sites, int(len(df)), total


def overpass(sites, cache: Path, radius=45, batch=15):
    cache.mkdir(parents=True, exist_ok=True)
    ways = {}
    for b in range(0, len(sites), batch):
        chunk = sites.iloc[b:b + batch]
        parts = []
        for x, y in zip(chunk.X, chunk.Y):
            lon, lat = FROM_NZTM.transform(x, y)
            parts.append(f'way(around:{radius},{lat:.6f},{lon:.6f})["highway"~"^({HIGHWAYS})$"];')
        q = "[out:json][timeout:120];(" + "".join(parts) + ");out geom;"
        key = cache / (hashlib.sha1(q.encode()).hexdigest() + ".json")
        if key.exists():
            data = json.loads(key.read_text())
        else:
            for attempt in range(8):
                try:
                    req = urllib.request.Request(OVERPASS, data=("data=" + urllib.parse.quote(q)).encode(), headers={"User-Agent": UA, "Accept": "*/*"})
                    with urllib.request.urlopen(req, timeout=180) as r:
                        data = json.load(r)
                    break
                except Exception as e:  # noqa: BLE001
                    print("overpass retry", attempt, e, file=sys.stderr)
                    time.sleep(10 * (attempt + 1))
            else:
                raise RuntimeError("overpass failed")
            key.write_text(json.dumps(data))
            time.sleep(4)
        for el in data["elements"]:
            if el["type"] == "way" and "geometry" in el:
                ways[el["id"]] = el
    return ways


def way_xy(el):
    lon = [p["lon"] for p in el["geometry"]]
    lat = [p["lat"] for p in el["geometry"]]
    x, y = TO_NZTM.transform(lon, lat)
    return np.c_[x, y]


def norm(s):
    return "".join(ch for ch in str(s).upper() if ch.isalnum())


def site_line(site, ways):
    """Merged centerline (NZTM metres) of the road at the crash point, or None."""
    p = Point(site.X, site.Y)
    cands = []
    for el in ways.values():
        xy = way_xy(el)
        if len(xy) < 2:
            continue
        d = LineString(xy).distance(p)
        if d <= 45:
            cands.append((d, el, xy))
    if not cands:
        return None, "no_osm_way"
    want = norm(site.crashLocation1)
    named = [c for c in cands if want and want in (norm(c[1]["tags"].get("name", "")), norm(c[1]["tags"].get("ref", "")), norm(c[1]["tags"].get("ref", "").replace("NZ", "SH")))]
    pool = named or cands
    nearest = min(pool, key=lambda c: c[0])
    tags = nearest[1]["tags"]
    key = (tags.get("name"), tags.get("ref"))
    same = [LineString(c[2]) for c in cands + [(0, w, way_xy(w)) for w in ways.values() if w["id"] not in {c[1]["id"] for c in cands}]
            if (c[1]["tags"].get("name"), c[1]["tags"].get("ref")) == key and LineString(c[2]).distance(p) < 1500]
    merged = linemerge(same)
    parts = list(merged.geoms) if merged.geom_type == "MultiLineString" else [merged]
    part = min(parts, key=lambda g: g.distance(p))
    xy = np.array(part.coords)
    if np.hypot(*np.diff(xy, axis=0).T).sum() < 150:
        return None, "road_too_short"
    return xy, "matched_name" if named else "matched_nearest"


def curve_at(xy, site, thr_ft=1700, max_gap_m=100.0):
    ck = bc.chain_kappa(xy)
    if ck is None:
        return None
    line = LineString(xy)
    s_crash = line.project(Point(site.X, site.Y))
    best, gap = None, 1e9
    for i, j in bc.stretches(ck, thr_ft * FT):
        lo, hi = ck["s"][i], ck["s"][j]
        g = 0.0 if lo <= s_crash <= hi else min(abs(lo - s_crash), abs(hi - s_crash))
        if g < gap:
            best, gap = (i, j), g
    if best is None or gap > max_gap_m:
        return None
    i, j = best
    st = bc.stretch_stats(ck, i, j)
    fit = rf.fit_stretch(xy, ck["cum"], float(ck["s"][i]), float(ck["s"][j]))
    return dict(rmin_m=st["rmin"], fit=fit, gap_m=gap, length_m=st["length"])


def metrics(err):
    e = np.array(err, float)
    return dict(n=int(len(e)), mean_signed_error_mph=float(e.mean()), median_signed_error_mph=float(np.median(e)), mean_abs_error_mph=float(np.abs(e).mean()),
                within_5_mph_pct=float((np.abs(e) <= 5).mean() * 100), within_10_mph_pct=float((np.abs(e) <= 10).mean() * 100),
                rydar_lower_than_posted_pct=float((e < 0).mean() * 100), p95_abs_error_mph=float(np.percentile(np.abs(e), 95)))


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("cas_csv", type=Path)
    ap.add_argument("--sites", type=int, default=400)
    ap.add_argument("--seed", type=int, default=11)
    ap.add_argument("--cache", type=Path, default=Path.home() / ".capy/work/ws2/nz_cache")
    ap.add_argument("--out", type=Path, default=None, help="write per-site CSV here")
    ap.add_argument("--write-results", action="store_true", help="merge into docs/results/ws2-radius-accuracy.json")
    a = ap.parse_args(argv)
    sites, n_adv, n_dedup = load_sites(a.cas_csv, a.sites, a.seed)
    ways = overpass(sites, a.cache)
    rows, status = [], {}
    for site in sites.itertuples():
        xy, st = site_line(site, ways)
        if xy is None:
            status[st] = status.get(st, 0) + 1
            continue
        c = curve_at(xy, site)
        if c is None or c["fit"] is None:
            status["no_curve_stretch_near_crash"] = status.get("no_curve_stretch_near_crash", 0) + 1
            continue
        surface = "unpaved" if str(site.roadSurface).lower().startswith("unsealed") else "paved"
        posted = site.advisorySpeed / KMH_PER_MPH
        f = c["fit"]
        bad = "fit_degenerate_used_profile_radius" in f.flags or "lal_radius_capped" in f.flags
        g, why = rf.guard_radius(f.radius_m, c["rmin_m"], f.rms_m, f.n_points, f.sweep_deg, bad)
        gc, _ = rf.guard_radius(f.radius_m, c["rmin_m"], f.rms_m, f.n_points, f.sweep_deg, bad, CONS)
        spd = lambda r_m: rf.advisory_speed_mph(r_m / FT, surface)  # noqa: E731
        rows.append(dict(x=site.X, y=site.Y, road=site.crashLocation1, surface=surface, posted_kmh=site.advisorySpeed, posted_mph=posted,
                         match=st, rmin_m=c["rmin_m"], fit_m=f.radius_m, guarded_m=g, guard_reason=why, guarded_cons_m=gc,
                         rydar_rmin_mph=spd(c["rmin_m"]), rydar_fit_mph=spd(f.radius_m), rydar_guarded_mph=spd(g), rydar_guarded_cons_mph=spd(gc)))
    df = pd.DataFrame(rows)
    out = dict(source="NZTA Crash Analysis System via Kaggle maryamrahmani/crash-analysis-system-cas-data-new-zealand (CC BY 4.0); geometry OpenStreetMap (ODbL)",
               cas_rows_with_advisory_open_road_no_intersection=n_adv, distinct_sites_after_150m_dedup=n_dedup, sites_sampled=len(sites), seed=a.seed,
               sites_evaluated=len(df), dropped=status)
    if len(df):
        for scope, sub in (("all", df), ("production_domain_rmin_le_600ft", df[df.rmin_m <= 600 * FT])):
            if not len(sub):
                continue
            res = {}
            for name, col in (("rmin", "rydar_rmin_mph"), ("fit", "rydar_fit_mph"), ("fit_guarded", "rydar_guarded_mph"), ("fit_guarded_cons", "rydar_guarded_cons_mph")):
                res[name] = metrics(sub[col] - sub.posted_mph)
                res[name]["pearson_r_with_posted"] = float(np.corrcoef(sub[col], sub.posted_mph)[0, 1]) if sub[col].std() > 0 else None
            rng = np.random.default_rng(0)
            base = np.abs(sub.rydar_rmin_mph - sub.posted_mph).to_numpy()
            for name, col in (("fit", "rydar_fit_mph"), ("fit_guarded", "rydar_guarded_mph"), ("fit_guarded_cons", "rydar_guarded_cons_mph")):
                gain = base - np.abs(sub[col] - sub.posted_mph).to_numpy()
                boots = [gain[rng.integers(0, len(gain), len(gain))].mean() for _ in range(2000)]
                res[name]["mae_reduction_vs_rmin_mph"] = dict(mean=float(gain.mean()), ci95_low=float(np.percentile(boots, 2.5)), ci95_high=float(np.percentile(boots, 97.5)),
                                                              note="paired bootstrap over sites, 2000 resamples, seed 0")
            out[scope] = res
        out["guard_reasons"] = df.guard_reason.value_counts().to_dict()
    if a.out is not None:
        df.to_csv(a.out, index=False)
    print(json.dumps(out, indent=1))
    if a.write_results:
        from sensitivity_eval import merge_json

        merge_json("nz_cas_validation", out, dict(command=f"python3 tools/advisory_validation/nz_cas_validation.py CAS.csv --sites {a.sites} --seed {a.seed} --write-results", seconds=0))


if __name__ == "__main__":
    main()
