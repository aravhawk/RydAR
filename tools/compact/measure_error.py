#!/usr/bin/env python3
"""Reconstruction error of a RYDC pack against the source curves.sqlite.

    python3 tools/compact/measure_error.py ios/RydAR/curves.sqlite ios/RydAR/curves.rydc [--out err.json] [--limit N]

Per curve: symmetric Hausdorff distance in meters between the stored polyline and the decoded
polyline (both treated as continuous lines, sampled every 0.25 m), plus vertex-wise stats.
"""
import argparse
import json
import math
import multiprocessing as mp
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rydc  # noqa: E402
from build_from_sqlite import records  # noqa: E402

M_LAT = rydc.M_PER_DEG_LAT


def _dense(xy, step=0.25):
    out = []
    for a, b in zip(xy, xy[1:]):
        n = max(1, int(math.ceil(math.hypot(*(b - a)) / step)))
        t = np.linspace(0, 1, n, endpoint=False)[:, None]
        out.append(a + (b - a) * t)
    out.append(xy[-1:])
    return np.vstack(out)


def _dist_to_poly(points, poly):
    a = poly[:-1][None]
    d = (poly[1:] - poly[:-1])[None]
    ll = (d ** 2).sum(-1)
    ll = np.where(ll < 1e-12, 1.0, ll)
    t = np.clip((((points[:, None] - a) * d).sum(-1)) / ll, 0, 1)
    proj = a + d * t[..., None]
    return np.sqrt(((points[:, None] - proj) ** 2).sum(-1)).min(1)


def hausdorff(orig_lonlat, dec_lonlat):
    lat0 = orig_lonlat[0][1]
    s = np.array([M_LAT * math.cos(math.radians(lat0)), M_LAT])
    o = (np.array(orig_lonlat) - np.array(orig_lonlat[0])) * s
    d = (np.array(dec_lonlat) - np.array(orig_lonlat[0])) * s
    do, dd = _dense(o), _dense(d)
    return max(_dist_to_poly(do, d).max(), _dist_to_poly(dd, o).max()), _dist_to_poly(do, d).mean()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("sqlite")
    ap.add_argument("pack")
    ap.add_argument("--out")
    ap.add_argument("--limit", type=int)
    a = ap.parse_args()
    pack = rydc.read_pack(a.pack)
    decoded = {c["id"]: c for c in pack.curves()}
    haus, mean_d, pieces = [], [], []
    missing = 0
    jobs = []
    for rec in records(a.sqlite, a.limit):
        c = decoded.get(rec["id"])
        if c is None:
            if rydc.can_warn(rec):
                missing += 1
            continue
        jobs.append((rec["coordinates"], c["coordinates"]))
        pieces.append(len(c["pieces"]))
    with mp.Pool(os.cpu_count() or 1) as pool:
        for h, m in pool.starmap(hausdorff, jobs, chunksize=512):
            haus.append(h)
            mean_d.append(m)
    haus = np.array(haus)
    mean_d = np.array(mean_d)
    res = {
        "curves_compared": int(len(haus)), "warnable_missing_from_pack": missing,
        "hausdorff_m": {"mean": float(haus.mean()), "p50": float(np.percentile(haus, 50)),
                         "p95": float(np.percentile(haus, 95)), "p99": float(np.percentile(haus, 99)),
                         "max": float(haus.max())},
        "mean_point_distance_m": {"mean": float(mean_d.mean()), "p95": float(np.percentile(mean_d, 95)),
                                   "max": float(mean_d.max())},
        "pieces_per_curve": {"mean": float(np.mean(pieces)), "max": int(max(pieces)),
                              "histogram": {int(k): int(v) for k, v in zip(*np.unique(pieces, return_counts=True))}},
    }
    print(json.dumps(res, indent=2))
    if a.out:
        json.dump(res, open(a.out, "w"), indent=2)


if __name__ == "__main__":
    main()
