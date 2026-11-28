#!/usr/bin/env python3
"""Validate RydAR's suggested curve speed against posted advisory-speed signs.

    python3 tools/advisory_validation/validate.py signs.csv --db ios/RydAR/curves.sqlite --out-dir out/

Input CSV columns (header row required, extra columns ignored):
    lat, lon, advisory_mph              required; the posted number on the sign
    photo_filename                      required for real data (the evidence photo)
    heading                             optional, degrees clockwise from true north, direction of travel
                                        (the way the camera pointed when the sign faced you)
    direction                           optional alias: degrees or a compass word (N, NE, ... NNW)
    notes                               optional free text
Lines starting with # are comments. A comment containing FAKE-EXAMPLE-DATA marks the file synthetic: the report
then carries a banner and the JSON sets "synthetic": true, so it can never be mistaken for field results.

Each sign is matched to the nearest curve in curves.sqlite (distance threshold; with a heading, only curves whose
road runs along the heading and that lie ahead of the sign, or within 15 m of it). A second curve almost as close
marks the match ambiguous; ambiguous signs are listed but excluded from the agreement numbers.
The suggested speed is what the app speaks: floor(sqrt(15 * R_ft * (0.15 - 0.02))) on paved (0.10 unpaved),
computed from the shipped radius (old) and from the robust fit (new), see tools/radius_fit.py.
Writes report.md, report.csv and summary.json.
"""
from __future__ import annotations

import argparse
import csv
import json
import math
import re
import sqlite3
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import radius_fit as rf  # noqa: E402

COMPASS = {"N": 0, "NNE": 22.5, "NE": 45, "ENE": 67.5, "E": 90, "ESE": 112.5, "SE": 135, "SSE": 157.5,
           "S": 180, "SSW": 202.5, "SW": 225, "WSW": 247.5, "W": 270, "WNW": 292.5, "NW": 315, "NNW": 337.5}
SYNTHETIC_MARK = "FAKE-EXAMPLE-DATA"


def parse_heading(row: dict):
    for key in ("heading", "direction"):
        v = (row.get(key) or "").strip()
        if not v:
            continue
        if v.upper() in COMPASS:
            return float(COMPASS[v.upper()])
        try:
            return float(v) % 360.0
        except ValueError:
            raise ValueError(f"unreadable {key}: {v!r}")
    return None


def load_signs(path: Path):
    """Returns (signs, synthetic). Each sign is a dict; unreadable rows carry an 'error' string."""
    text = Path(path).read_text(encoding="utf-8-sig")
    synthetic = SYNTHETIC_MARK in text
    lines = [ln for ln in text.splitlines() if ln.strip() and not ln.lstrip().startswith("#")]
    reader = csv.DictReader(lines)
    signs = []
    for n, raw in enumerate(reader, start=1):
        row = {(k or "").strip().lower(): (v or "").strip() for k, v in raw.items()}
        sign = dict(row_number=n, photo_filename=row.get("photo_filename", ""), notes=row.get("notes", ""))
        try:
            sign["lat"] = float(row["lat"])
            sign["lon"] = float(row["lon"])
            sign["advisory_mph"] = float(row["advisory_mph"])
            if not (-90 <= sign["lat"] <= 90 and -180 <= sign["lon"] <= 180):
                raise ValueError("lat/lon out of range")
            sign["heading"] = parse_heading(row)
        except (KeyError, ValueError) as e:
            sign["error"] = f"bad row: {e}"
        signs.append(sign)
    return signs, synthetic


def to_local_m(lonlat: np.ndarray, lat0: float, lon0: float) -> np.ndarray:
    a = np.asarray(lonlat, float)
    return np.c_[(a[:, 0] - lon0) * 111_320.0 * math.cos(math.radians(lat0)), (a[:, 1] - lat0) * 110_540.0]


def nearest_on_polyline(xy: np.ndarray):
    """Distance from the origin to the polyline, the nearest point, and the road direction there (radians)."""
    a, b = xy[:-1], xy[1:]
    ab = b - a
    L2 = np.maximum((ab ** 2).sum(axis=1), 1e-12)
    t = np.clip(-(a * ab).sum(axis=1) / L2, 0.0, 1.0)
    p = a + ab * t[:, None]
    d = np.hypot(p[:, 0], p[:, 1])
    i = int(np.argmin(d))
    return float(d[i]), p[i], math.atan2(ab[i, 1], ab[i, 0])


def axis_diff_deg(a_deg: float, b_deg: float) -> float:
    d = abs(a_deg - b_deg) % 180.0
    return min(d, 180.0 - d)


def match_sign(sign: dict, con: sqlite3.Connection, max_dist_m: float = 120.0, heading_tol_deg: float = 50.0,
               near_m: float = 15.0, ambiguity_m: float = 30.0):
    """Returns dict(status, curve, distance_m, ambiguous_with) for one sign.

    status: matched | ambiguous | no_match. curve is the sqlite row (dict) of the best candidate.
    """
    lat, lon, heading = sign["lat"], sign["lon"], sign.get("heading")
    dlat = max_dist_m / 110_540.0
    dlon = max_dist_m / (111_320.0 * max(math.cos(math.radians(lat)), 0.05))
    rows = con.execute(
        "select id, road_name, surface, radius_ft, turn_dir, deflection_deg, coordinates_json from curves "
        "where max_lat >= ? and min_lat <= ? and max_lon >= ? and min_lon <= ?",
        (lat - dlat, lat + dlat, lon - dlon, lon + dlon)).fetchall()
    cands = []
    for cid, road, surface, radius_ft, turn_dir, defl, cj in rows:
        xy = to_local_m(np.array(json.loads(cj), float), lat, lon)
        if len(xy) < 2:
            continue
        dist, p, road_dir = nearest_on_polyline(xy)
        if dist > max_dist_m:
            continue
        if heading is not None:
            road_bearing = (90.0 - math.degrees(road_dir)) % 360.0
            if axis_diff_deg(road_bearing, heading) > heading_tol_deg:
                continue
            ahead = p[0] * math.sin(math.radians(heading)) + p[1] * math.cos(math.radians(heading))
            if dist > near_m and ahead <= 0:
                continue
        cands.append(dict(id=cid, road_name=road, surface=surface, radius_ft=radius_ft, turn_dir=turn_dir,
                          deflection_deg=defl, coordinates=cj, distance_m=dist))
    cands.sort(key=lambda c: c["distance_m"])
    if not cands:
        return dict(status="no_match", curve=None, distance_m=None, ambiguous_with=[])
    best = cands[0]
    close = [c["id"] for c in cands[1:] if c["distance_m"] - best["distance_m"] <= ambiguity_m]
    return dict(status="ambiguous" if close else "matched", curve=best, distance_m=best["distance_m"], ambiguous_with=close)


def suggested(curve: dict):
    """(old_mph, new_mph, new_radius_ft, guarded_mph) for a matched curve. new and guarded are None when the fit is unusable."""
    surface = rf.road_surface(curve["surface"])
    old = rf.advisory_speed_mph(curve["radius_ft"], surface)
    coords = np.array(json.loads(curve["coordinates"]), float)
    xy = to_local_m(coords, coords[:, 1].mean(), coords[0, 0])
    fit = rf.estimate_radius(xy, mode="lal") if len(xy) >= 4 else None
    if fit is None or "fit_degenerate_used_profile_radius" in fit.flags:
        return old, None, None, None
    bad = "lal_radius_capped" in fit.flags
    g, _ = rf.guard_radius(fit.radius_m, curve["radius_ft"] * rf.FT, fit.rms_m, fit.n_points, fit.sweep_deg, bad)
    return old, rf.advisory_speed_mph(fit.radius_ft, surface), fit.radius_ft, rf.advisory_speed_mph(g / rf.FT, surface)


def agreement(errors):
    e = np.array(errors, float)
    if len(e) == 0:
        return dict(n=0)
    return dict(n=int(len(e)), exact_pct=float((e == 0).mean() * 100), within_5_mph_pct=float((np.abs(e) <= 5).mean() * 100),
                within_10_mph_pct=float((np.abs(e) <= 10).mean() * 100), mean_signed_error_mph=float(e.mean()),
                median_signed_error_mph=float(np.median(e)), mean_abs_error_mph=float(np.abs(e).mean()),
                rydar_lower_than_sign_pct=float((e < 0).mean() * 100))


def validate(signs_path: Path, db_path: Path, only_notes: str = "", **kw):
    signs, synthetic = load_signs(signs_path)
    if only_notes:
        signs = [s for s in signs if re.search(only_notes, s["notes"])]
    con = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True)
    rows, err_old, err_new, err_old_for_new, err_guarded = [], [], [], [], []
    for s in signs:
        rec = dict(row_number=s["row_number"], photo_filename=s["photo_filename"], lat=s.get("lat"), lon=s.get("lon"),
                   heading=s.get("heading"), posted_mph=s.get("advisory_mph"), notes=s["notes"], status="bad_row" if "error" in s else "",
                   curve_id="", road_name="", distance_m="", ambiguous_with="", old_radius_ft="", new_radius_ft="", rydar_old_mph="",
                   rydar_new_mph="", rydar_guarded_mph="", error_old_mph="", error_new_mph="", error_guarded_mph="")
        if "error" in s:
            rec["notes"] = (rec["notes"] + " " + s["error"]).strip()
            rows.append(rec)
            continue
        m = match_sign(s, con, **kw)
        rec["status"] = m["status"]
        if m["curve"] is not None:
            c = m["curve"]
            rec.update(curve_id=c["id"], road_name=c["road_name"] or "", distance_m=round(m["distance_m"], 1),
                       ambiguous_with=";".join(m["ambiguous_with"]), old_radius_ft=round(c["radius_ft"], 1))
            old, new, new_r, guarded = suggested(c)
            rec.update(rydar_old_mph=old, error_old_mph=old - s["advisory_mph"])
            if new is not None:
                rec.update(new_radius_ft=round(new_r, 1), rydar_new_mph=new, error_new_mph=new - s["advisory_mph"],
                           rydar_guarded_mph=guarded, error_guarded_mph=guarded - s["advisory_mph"])
            if m["status"] == "matched":
                err_old.append(old - s["advisory_mph"])
                if new is not None:
                    err_new.append(new - s["advisory_mph"])
                    err_guarded.append(guarded - s["advisory_mph"])
                    err_old_for_new.append(old - s["advisory_mph"])
        rows.append(rec)
    con.close()
    counts = {k: sum(1 for r in rows if r["status"] == k) for k in ("matched", "ambiguous", "no_match", "bad_row")}
    summary = dict(synthetic=synthetic, signs=len(rows), **counts,
                   old_radius_rmin=agreement(err_old), new_radius_fit=agreement(err_new), new_radius_fit_guarded=agreement(err_guarded),
                   old_radius_rmin_same_signs_as_fit=agreement(err_old_for_new),
                   note="Agreement uses unambiguous matches only. Error = RydAR spoken speed minus posted advisory (mph).")
    return rows, summary


def write_reports(rows, summary, out_dir: Path, signs_path: Path):
    out_dir.mkdir(parents=True, exist_ok=True)
    cols = list(rows[0].keys()) if rows else ["row_number"]
    with open(out_dir / "report.csv", "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=cols)
        w.writeheader()
        w.writerows(rows)
    (out_dir / "summary.json").write_text(json.dumps(summary, indent=1))

    def line(name, a):
        if not a.get("n"):
            return f"| {name} | 0 | | | | | | |"
        return (f"| {name} | {a['n']} | {a['exact_pct']:.0f}% | {a['within_5_mph_pct']:.0f}% | {a['within_10_mph_pct']:.0f}% | "
                f"{a['mean_signed_error_mph']:+.1f} | {a['median_signed_error_mph']:+.1f} | {a['mean_abs_error_mph']:.1f} |")

    md = []
    if summary["synthetic"]:
        md += ["> **SYNTHETIC EXAMPLE DATA. These are not field results and must not be reported as measurements.**", ""]
    md += [f"# Advisory sign validation: {signs_path.name}", "",
           f"Signs: {summary['signs']}. Matched: {summary['matched']}. Ambiguous: {summary['ambiguous']}. "
           f"No curve found: {summary['no_match']}. Unreadable rows: {summary['bad_row']}.", "",
           "Error = RydAR spoken speed minus posted advisory speed, in mph. Negative means RydAR says slower than the sign. "
           "Only unambiguous matches are counted.", "",
           "| Radius method | Signs | Exact | Within 5 mph | Within 10 mph | Mean error | Median error | Mean abs error |",
           "|---|---|---|---|---|---|---|---|",
           line("old (shipped rmin)", summary["old_radius_rmin"]),
           line("new (robust fit)", summary["new_radius_fit"]),
           line("new, guarded (fit_guarded)", summary["new_radius_fit_guarded"]),
           line("old, same signs as new", summary["old_radius_rmin_same_signs_as_fit"]), "",
           "## Per sign", "",
           "| # | photo | posted | RydAR old | RydAR new | RydAR guarded | status | curve | distance m | road |", "|---|---|---|---|---|---|---|---|---|---|"]
    for r in rows:
        md.append(f"| {r['row_number']} | {r['photo_filename']} | {r['posted_mph']} | {r['rydar_old_mph']} | {r['rydar_new_mph']} | {r['rydar_guarded_mph']} | "
                  f"{r['status']}{' (' + r['ambiguous_with'] + ')' if r['ambiguous_with'] else ''} | {r['curve_id']} | {r['distance_m']} | {r['road_name']} |")
    (out_dir / "report.md").write_text("\n".join(md) + "\n")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("signs_csv", type=Path)
    ap.add_argument("--db", type=Path, default=Path("ios/RydAR/curves.sqlite"))
    ap.add_argument("--out-dir", type=Path, default=Path("advisory_validation_out"))
    ap.add_argument("--max-dist", type=float, default=120.0, help="metres from sign to curve (default 120)")
    ap.add_argument("--heading-tol", type=float, default=50.0, help="degrees between heading and road axis (default 50)")
    ap.add_argument("--ambiguity", type=float, default=30.0, help="a second curve within this many metres extra marks the match ambiguous")
    ap.add_argument("--only-notes", default="", help="regex; keep only signs whose notes match (e.g. 'W1-[1-5]' for OSM curve-warning signs)")
    a = ap.parse_args(argv)
    rows, summary = validate(a.signs_csv, a.db, only_notes=a.only_notes, max_dist_m=a.max_dist, heading_tol_deg=a.heading_tol, ambiguity_m=a.ambiguity)
    write_reports(rows, summary, a.out_dir, a.signs_csv)
    print(json.dumps(summary, indent=1))


if __name__ == "__main__":
    main()
