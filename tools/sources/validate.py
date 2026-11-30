"""Compare two curve record files for one state with the Arkansas match rule.

    python3 tools/sources/validate.py <A.sqlite> <B.sqlite> --crs 5070 --out result.json [--a-name hpms --b-name osm]

Match rule (both directions): a curve matches the other source when at least 50% of its length lies
within 15 m of that source's curve polylines. Radius agreement is measured on A -> best partner pairs,
relative to A's radius. Populations: every curve, and the set the app warns from (quality_flags = ''
AND closed_loop = 0 AND radius_ft >= 50). Also reports vertex density and surface-known share of A.
"""

from __future__ import annotations

import argparse
import json
import sqlite3
import time
from pathlib import Path

import numpy as np
import pandas as pd
import shapely
from pyproj import Transformer

BUFFER_M = 15.0
MIN_OVERLAP = 0.5
WARNABLE_SQL = "quality_flags = '' AND closed_loop = 0 AND radius_ft >= 50 AND LOWER(COALESCE(rd_class, '')) NOT LIKE '%private%' AND LOWER(COALESCE(rd_class, '')) NOT LIKE '%ramp%' AND LOWER(TRIM(COALESCE(rd_design, ''))) IN ('', 'single carriageway', 'dual carriageway', 'frontage road', 'sc', 'dc', 'dual carriage')"
CRS_BY_STATE = {"AK": 3338, "HI": 26904}


def load(path: Path, crs: int) -> pd.DataFrame:
    connection = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    frame = pd.read_sql_query(
        "SELECT id, road_name, surface, radius_ft, rd_class, rd_design, quality_flags, closed_loop, coordinates_json FROM curves", connection)
    connection.close()
    to_crs = Transformer.from_crs(4326, crs, always_xy=True)
    lines = []
    vertices = 0
    for text in frame.pop("coordinates_json"):
        xy = np.array(json.loads(text))
        vertices += len(xy)
        x, y = to_crs.transform(xy[:, 0], xy[:, 1])
        lines.append(shapely.linestrings(np.c_[x, y]))
    frame["geom"] = lines
    frame["surface_grp"] = frame["surface"].map(norm_surface)
    frame["eligible"] = can_warn(frame)
    return frame


RAMP_FREE_DESIGNS = {"", "single carriageway", "dual carriageway", "frontage road", "sc", "dc", "dual carriage"}


def can_warn(frame: pd.DataFrame) -> pd.Series:
    """The app's canWarn (ios/RydAR/TripEngine.swift): no quality flag, not a closed loop, radius at least 50 ft, class not private or ramp, design not a ramp."""
    road_class = frame["rd_class"].fillna("").str.lower()
    design = frame["rd_design"].fillna("").str.strip().str.lower()
    return ((frame["quality_flags"] == "") & (frame["closed_loop"] == 0) & (frame["radius_ft"] >= 50) & ~road_class.str.contains("private")
            & ~road_class.str.contains("ramp") & design.isin(RAMP_FREE_DESIGNS))


def norm_surface(label) -> str:
    """paved / unpaved / unknown from the record's surface text (OSM and HPMS records already use these three)."""
    name = (label or "").strip().lower()
    if name in ("paved", "unpaved", "unknown"):
        return name
    if name in ("", "u?"):
        return "unknown"
    if name in ("asphalt", "concrete", "chipseal", "chip seal") or (name.startswith("p") and not name.startswith("pr")):
        return "paved"
    return "unpaved"


def match(source: pd.DataFrame, other: pd.DataFrame) -> pd.DataFrame:
    """Overlap fraction, best partner index and partner radius for each curve of source."""
    other_geoms = other["geom"].values
    radius = other["radius_ft"].values
    src, oth = shapely.STRtree(other_geoms).query(source["geom"].values, predicate="dwithin", distance=BUFFER_M)
    frac = np.zeros(len(source))
    partner = np.full(len(source), -1)
    order = np.argsort(src, kind="stable")
    src, oth = src[order], oth[order]
    bounds = np.searchsorted(src, np.arange(len(source) + 1))
    lines = source["geom"].values
    for s in np.unique(src):
        candidates = oth[bounds[s]:bounds[s + 1]]
        line = lines[s]
        if line.length <= 0:
            continue
        buffers = shapely.buffer(other_geoms[candidates], BUFFER_M)
        frac[s] = line.intersection(shapely.union_all(buffers)).length / line.length
        partner[s] = candidates[int(np.argmax([line.intersection(b).length for b in buffers]))]
    result = pd.DataFrame({"overlap": frac, "partner": partner})
    result["matched"] = result["overlap"] >= MIN_OVERLAP
    result["partner_radius_ft"] = np.where(result["partner"] >= 0, radius[np.maximum(result["partner"], 0)], np.nan)
    return result


def pct(mask) -> float | None:
    return round(100.0 * float(np.mean(mask)), 2) if len(mask) else None


def radius_stats(a_ft: np.ndarray, b_ft: np.ndarray) -> dict:
    if not len(a_ft):
        return {"pairs": 0}
    diff = np.abs(b_ft - a_ft)
    rel = diff / a_ft
    return {"pairs": int(len(a_ft)), "median_abs_diff_ft": round(float(np.median(diff)), 2),
            "median_abs_diff_pct": round(100 * float(np.median(rel)), 2), "within_10pct": pct(rel <= 0.10),
            "within_20pct": pct(rel <= 0.20), "median_ratio_b_over_a": round(float(np.median(b_ft / a_ft)), 4)}


def compare(a_path: Path, b_path: Path, crs: int, a_name: str = "a", b_name: str = "b", populations: tuple = ("app_eligible_both", "a_eligible_vs_b_all", "all_vs_all")) -> dict:
    t0 = time.time()
    a_all, b_all = load(a_path, crs), load(b_path, crs)
    out = {"match_rule": f"at least {int(MIN_OVERLAP * 100)}% of a curve's length within {BUFFER_M:.0f} m of the other source's curves",
           "a": a_name, "b": b_name,
           "surface_known_share_a_pct": pct((a_all["surface_grp"] != "unknown").values),
           "surface_known_share_b_pct": pct((b_all["surface_grp"] != "unknown").values)}
    for label, a_sel, b_sel in (
        ("app_eligible_both", a_all[a_all["eligible"]], b_all[b_all["eligible"]]),
        ("a_eligible_vs_b_all", a_all[a_all["eligible"]], b_all),
        ("all_vs_all", a_all, b_all),
    ):
        if label not in populations:
            continue
        a_sel, b_sel = a_sel.reset_index(drop=True), b_sel.reset_index(drop=True)
        a2b, b2a = match(a_sel, b_sel), match(b_sel, a_sel)
        pairs = a2b[a2b["matched"]]
        out[label] = {
            f"{a_name}_curves": int(len(a_sel)), f"{b_name}_curves": int(len(b_sel)),
            f"{a_name}_recalled_by_{b_name}_pct": pct(a2b["matched"].values),
            f"{b_name}_confirmed_by_{a_name}_pct": pct(b2a["matched"].values),
            "radius_agreement": radius_stats(a_sel.loc[pairs.index, "radius_ft"].values, pairs["partner_radius_ft"].values),
        }
        a_surface = a_sel.loc[pairs.index, "surface_grp"].values
        b_surface = b_sel["surface_grp"].values[pairs["partner"].values]
        both = (a_surface != "unknown") & (b_surface != "unknown")
        out[label]["surface_agreement_known_both"] = {"pairs": int(both.sum()), "agree_pct": pct(a_surface[both] == b_surface[both])}
    out["seconds"] = round(time.time() - t0, 1)
    return out


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("a")
    parser.add_argument("b")
    parser.add_argument("--crs", type=int, default=5070)
    parser.add_argument("--a-name", default="a")
    parser.add_argument("--b-name", default="b")
    parser.add_argument("--out")
    parser.add_argument("--populations", default="app_eligible_both,a_eligible_vs_b_all,all_vs_all")
    args = parser.parse_args()
    result = compare(Path(args.a), Path(args.b), args.crs, args.a_name, args.b_name, tuple(args.populations.split(",")))
    if args.out:
        Path(args.out).parent.mkdir(parents=True, exist_ok=True)
        Path(args.out).write_text(json.dumps(result, indent=1))
    print(json.dumps(result, indent=1))
