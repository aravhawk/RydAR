#!/usr/bin/env python3
"""Compare OSM-derived Arkansas curves with the Arkansas GIS Office curves shipped in ios/RydAR/curves.sqlite.

  python3 tools/osm/build_state.py AR
  python3 tools/osm/validate_arkansas.py          # writes WORK/results/arkansas_validation.json

Match rule (both directions use the same rule, in EPSG:26915 metres):
  curve A matches the other source when at least 50% of A's length lies within 15 m of the
  curve polylines of the other source (union of 15 m buffers of every candidate within 15 m).
  A's best partner is the candidate with the largest overlap length. Radius agreement is
  measured on A -> best partner pairs, relative to the Arkansas GIS radius.
Population: the set the app actually warns from (quality_flags = '' AND closed_loop = 0 AND
radius_ft >= 50), plus an unfiltered run. Both sources use the same detector (build_curves.detect).
"""

from __future__ import annotations

import json
import sqlite3
import sys
import time
from pathlib import Path

import numpy as np
import pandas as pd
import shapely
from pyproj import Transformer

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_state as bs  # noqa: E402

REPO = Path(__file__).resolve().parents[2]
ACF_DB = REPO / "ios" / "RydAR" / "curves.sqlite"
OSM_DB = bs.WORK / "records" / "AR.sqlite"
OUT = bs.WORK / "results" / "arkansas_validation.json"
BUFFER_M = 15.0
MIN_OVERLAP = 0.5
TO_UTM = Transformer.from_crs(4326, 26915, always_xy=True)
ELIGIBLE = "quality_flags = '' AND closed_loop = 0 AND radius_ft >= 50"
SEED = 20261128


def load(path: Path, where: str, extra_cols: str = "") -> pd.DataFrame:
    connection = sqlite3.connect(path)
    frame = pd.read_sql_query(
        f"SELECT id, county, road_name, surface, radius_ft, deflection_deg, length_m, rd_class, rd_design, "
        f"quality_flags, closed_loop, lat, lon, coordinates_json{extra_cols} FROM curves {where}", connection)
    connection.close()
    lines = []
    for text in frame.pop("coordinates_json"):
        xy = np.array(json.loads(text))
        x, y = TO_UTM.transform(xy[:, 0], xy[:, 1])
        lines.append(shapely.linestrings(np.c_[x, y]))
    frame["geom"] = lines
    return frame


def acf_surface(label: str) -> str:
    name = (label or "").strip().lower()
    if name in ("", "unknown", "u?"):
        return "unknown"
    if name.startswith("p") and not name.startswith("pr"):
        return "paved"
    if name in ("asphalt", "concrete", "chipseal", "chip seal"):
        return "paved"
    return "unpaved"


def acf_class(label: str) -> str:
    if not isinstance(label, str) or not label:
        return "(blank)"
    return {"CO": "County", "MU": "Municipal"}.get(label, label)


def match(source: pd.DataFrame, other: pd.DataFrame, buffer_m: float = BUFFER_M, min_overlap: float = MIN_OVERLAP) -> pd.DataFrame:
    """For each curve in source: overlap fraction with the union of nearby other curves, best partner, radius of partner."""
    tree = shapely.STRtree(other["geom"].values)
    other_geoms = other["geom"].values
    radius = other["radius_ft"].values
    hits_src, hits_other = tree.query(source["geom"].values, predicate="dwithin", distance=buffer_m)
    by_source: dict[int, list[int]] = {}
    for s, o in zip(hits_src.tolist(), hits_other.tolist()):
        by_source.setdefault(s, []).append(o)
    frac = np.zeros(len(source))
    partner = np.full(len(source), -1)
    for s, candidates in by_source.items():
        line = source["geom"].values[s]
        length = line.length
        if length <= 0:
            continue
        buffers = shapely.buffer(other_geoms[candidates], buffer_m)
        union = shapely.union_all(buffers)
        frac[s] = line.intersection(union).length / length
        overlaps = [line.intersection(b).length for b in buffers]
        partner[s] = candidates[int(np.argmax(overlaps))]
    result = pd.DataFrame({"overlap": frac, "partner": partner})
    result["matched"] = result["overlap"] >= min_overlap
    result["partner_radius_ft"] = np.where(result["partner"] >= 0, radius[np.maximum(result["partner"], 0)], np.nan)
    return result


def pct(mask) -> float:
    return round(100.0 * float(np.mean(mask)), 2) if len(mask) else float("nan")


def breakdown(frame: pd.DataFrame, key: str) -> list[dict]:
    rows = []
    for value, sub in frame.groupby(key, dropna=False):
        rows.append({key: str(value), "n": int(len(sub)), "matched": int(sub["matched"].sum()), "match_pct": pct(sub["matched"].values)})
    return sorted(rows, key=lambda r: -r["n"])


def radius_stats(pairs: pd.DataFrame) -> dict:
    """pairs has acf_ft and osm_ft."""
    if pairs.empty:
        return {}
    diff = (pairs["osm_ft"] - pairs["acf_ft"]).abs()
    rel = diff / pairs["acf_ft"]
    return {
        "pairs": int(len(pairs)),
        "median_abs_diff_ft": round(float(diff.median()), 2),
        "mean_abs_diff_ft": round(float(diff.mean()), 2),
        "median_abs_diff_pct_of_acf": round(100 * float(rel.median()), 2),
        "within_10pct": pct((rel <= 0.10).values),
        "within_20pct": pct((rel <= 0.20).values),
        "median_signed_ratio_osm_over_acf": round(float((pairs["osm_ft"] / pairs["acf_ft"]).median()), 4),
    }


def examples(frame: pd.DataFrame, n: int, rng, columns: list[str]) -> list[dict]:
    if frame.empty:
        return []
    pick = frame.iloc[rng.choice(len(frame), size=min(n, len(frame)), replace=False)]
    return json.loads(pick[columns].round(5).to_json(orient="records"))


def main() -> None:
    t0 = time.time()
    rng = np.random.default_rng(SEED)
    out: dict = {"match_rule": f"at least {int(MIN_OVERLAP * 100)}% of a curve's length within {BUFFER_M:.0f} m of the other source's curves", "seed": SEED}
    acf_all = load(ACF_DB, "")
    osm_all = load(OSM_DB, "", ", (SELECT highway FROM curve_extra e WHERE e.id = curves.id) AS highway, (SELECT surface_source FROM curve_extra e WHERE e.id = curves.id) AS surface_source")
    osm_all["osm_class"] = osm_all["highway"]
    acf_all["surface_grp"] = acf_all["surface"].map(acf_surface)
    acf_all["class_grp"] = acf_all["rd_class"].map(acf_class)
    eligible_acf = (acf_all["quality_flags"] == "") & (acf_all["closed_loop"] == 0) & (acf_all["radius_ft"] >= 50)
    eligible_osm = (osm_all["quality_flags"] == "") & (osm_all["closed_loop"] == 0) & (osm_all["radius_ft"] >= 50)
    out["counts"] = {"acf_total": int(len(acf_all)), "acf_eligible": int(eligible_acf.sum()),
                     "osm_total": int(len(osm_all)), "osm_eligible": int(eligible_osm.sum())}
    print(out["counts"], flush=True)

    ways = bs.read_highways(bs.download.download_state("AR"))
    ways_utm = ways.to_crs(26915)
    service = bs.pyogrio.read_dataframe(bs.download.download_state("AR"), layer="lines", where="highway IN ('service','road','pedestrian','busway')").to_crs(26915)
    road_tree = shapely.STRtree(ways_utm.geometry.values)
    service_tree = shapely.STRtree(service.geometry.values)
    print("ways loaded", time.time() - t0, flush=True)

    all_osm = pd.Series(True, index=osm_all.index)
    for label, a_mask, o_mask in (("eligible", eligible_acf, eligible_osm), ("acf_eligible_vs_osm_all", eligible_acf, all_osm), ("all", pd.Series(True, index=acf_all.index), pd.Series(True, index=osm_all.index))):
        acf = acf_all[a_mask].reset_index(drop=True)
        osm = osm_all[o_mask].reset_index(drop=True)
        a2o = match(acf, osm)
        o2a = match(osm, acf)
        acf = pd.concat([acf, a2o], axis=1)
        osm = pd.concat([osm, o2a], axis=1)
        if label == "acf_eligible_vs_osm_all":
            section_sensitivity = {}
            for buffer_m, overlap in ((10.0, 0.5), (15.0, 0.5), (30.0, 0.5), (15.0, 0.25), (15.0, 0.75), (30.0, 0.25)):
                sens = match(acf, osm, buffer_m, overlap)
                section_sensitivity[f"buffer_{buffer_m:g}m_overlap_{int(overlap * 100)}pct"] = pct(sens["matched"].values)
            out["acf_eligible_recall_by_osm_all_sensitivity_pct"] = section_sensitivity
        section: dict = {
            "acf_curves": int(len(acf)), "osm_curves": int(len(osm)),
            "acf_recall_by_osm": {"matched": int(acf["matched"].sum()), "pct": pct(acf["matched"].values)},
            "osm_precision_by_acf": {"matched": int(osm["matched"].sum()), "pct": pct(osm["matched"].values)},
        }
        pairs = acf[acf["matched"]]
        pair_frame = pd.DataFrame({"acf_ft": pairs["radius_ft"].values, "osm_ft": pairs["partner_radius_ft"].values})
        section["radius_agreement_acf_to_best_osm"] = radius_stats(pair_frame)
        for threshold in (300, 150):
            sel = acf["radius_ft"] < threshold
            section[f"acf_recall_radius_lt_{threshold}ft"] = {"n": int(sel.sum()), "pct": pct(acf.loc[sel, "matched"].values)}
        section["acf_recall_by_class"] = breakdown(acf, "class_grp")
        section["acf_recall_by_surface"] = breakdown(acf, "surface_grp")
        section["acf_recall_by_class_surface"] = breakdown(acf.assign(cs=acf["class_grp"] + " / " + acf["surface_grp"]), "cs")
        section["osm_precision_by_highway"] = breakdown(osm, "osm_class")
        section["osm_precision_by_quality_flags"] = breakdown(osm.assign(qf=osm["quality_flags"].replace("", "(clean)")), "qf")[:8]
        section["osm_precision_by_surface"] = breakdown(osm, "surface")
        section["osm_precision_by_surface_source"] = breakdown(osm, "surface_source")
        by_class = {}
        for value, sub in pairs.groupby("class_grp"):
            by_class[str(value)] = radius_stats(pd.DataFrame({"acf_ft": sub["radius_ft"].values, "osm_ft": sub["partner_radius_ft"].values}))
        section["radius_agreement_by_acf_class"] = by_class
        partner_rows = osm.iloc[pairs["partner"].values]
        confusion = pd.crosstab(pairs["surface_grp"].values, partner_rows["surface"].values)
        section["surface_confusion_acf_rows_osm_cols_matched_pairs"] = {r: {c: int(v) for c, v in row.items()} for r, row in confusion.iterrows()}
        inferred = (partner_rows["surface_source"] == "class").values
        by_inferred = pd.crosstab(partner_rows["highway"].values[inferred], pairs["surface_grp"].values[inferred])
        section["class_inferred_paved_osm_highway_vs_acf_surface"] = {r: {c: int(v) for c, v in row.items()} for r, row in by_inferred.iterrows()}
        tagged = (partner_rows["surface_source"] == "tag").values
        both_known = tagged & (pairs["surface_grp"].values != "unknown")
        agree = pairs["surface_grp"].values[both_known] == partner_rows["surface"].values[both_known]
        section["surface_agreement_osm_tagged_vs_acf_known"] = {"pairs": int(both_known.sum()), "agree_pct": pct(agree)}
        both_known = (partner_rows["surface"].values != "unknown") & (pairs["surface_grp"].values != "unknown")
        agree = pairs["surface_grp"].values[both_known] == partner_rows["surface"].values[both_known]
        section["surface_agreement_osm_tag_or_class_vs_acf_known"] = {"pairs": int(both_known.sum()), "agree_pct": pct(agree)}
        by_surface = {}
        for value, sub in pairs.groupby("surface_grp"):
            by_surface[str(value)] = radius_stats(pd.DataFrame({"acf_ft": sub["radius_ft"].values, "osm_ft": sub["partner_radius_ft"].values}))
        section["radius_agreement_by_acf_surface"] = by_surface

        missing = acf[~acf["matched"]].copy()
        points = shapely.points(TO_UTM.transform(missing["lon"].values, missing["lat"].values)[0], TO_UTM.transform(missing["lon"].values, missing["lat"].values)[1])
        near_road = np.zeros(len(missing), bool)
        near_service = np.zeros(len(missing), bool)
        if len(missing):
            hit = road_tree.query(points, predicate="dwithin", distance=BUFFER_M)
            near_road[np.unique(hit[0])] = True
            hit = service_tree.query(points, predicate="dwithin", distance=BUFFER_M)
            near_service[np.unique(hit[0])] = True
        missing["why"] = np.where(near_road, "osm_road_present_no_matching_curve", np.where(near_service, "only_excluded_service_or_road_class_nearby", "no_osm_road_within_15m"))
        section["acf_missing_total"] = int(len(missing))
        section["acf_missing_reason"] = {k: int(v) for k, v in missing["why"].value_counts().items()}
        section["acf_missing_by_class_surface_reason"] = breakdown(missing.assign(k=missing["class_grp"] + " / " + missing["surface_grp"] + " / " + missing["why"]).assign(matched=False), "k")
        extra = osm[~osm["matched"]]
        section["osm_extra_total"] = int(len(extra))
        if label in ("eligible", "acf_eligible_vs_osm_all"):
            cols = ["id", "road_name", "rd_class", "surface", "radius_ft", "lat", "lon"]
            section["examples"] = {
                "matched_acf_to_osm": examples(pairs.assign(osm_radius_ft=pairs["partner_radius_ft"]), 10, rng, cols + ["osm_radius_ft", "overlap"]),
                "acf_missing_in_osm": examples(missing, 10, rng, cols + ["why"]),
                "osm_extra_not_in_acf": examples(extra, 10, rng, ["id", "road_name", "rd_class", "surface", "radius_ft", "lat", "lon", "surface_source"]),
            }
            section["radius_agreement_pairs_csv_rows"] = int(len(pair_frame))
        out[label] = section
        print(label, "done", time.time() - t0, flush=True)
    fixture = acf_all[acf_all["id"] == "007-2-3"].reset_index(drop=True)
    if len(fixture):
        near = osm_all[(osm_all["max_lat"] > fixture["lat"][0] - 0.001) & (osm_all["min_lat"] < fixture["lat"][0] + 0.001)
                       & (osm_all["max_lon"] > fixture["lon"][0] - 0.001) & (osm_all["min_lon"] < fixture["lon"][0] + 0.001)].reset_index(drop=True)
        found = match(fixture, near) if len(near) else None
        if found is not None and bool(found["matched"][0]):
            partner = near.iloc[int(found["partner"][0])]
            out["fixture_curve_007_2_3"] = {
                "road": fixture["road_name"][0], "gis_radius_ft": round(float(fixture["radius_ft"][0]), 1),
                "osm_radius_ft": round(float(partner["radius_ft"]), 1), "overlap_fraction": round(float(found["overlap"][0]), 3),
                "osm_quality_flags": partner["quality_flags"],
                "radius_ratio_osm_over_gis": round(float(partner["radius_ft"] / fixture["radius_ft"][0]), 3),
            }
        else:
            out["fixture_curve_007_2_3"] = {"matched": False}
    out["runtime_s"] = round(time.time() - t0, 1)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(out, indent=1))
    print(json.dumps({k: out["eligible"][k] for k in ("acf_curves", "osm_curves", "acf_recall_by_osm", "osm_precision_by_acf", "radius_agreement_acf_to_best_osm")}, indent=1))


if __name__ == "__main__":
    main()
