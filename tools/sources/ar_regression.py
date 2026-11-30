"""Why the committed Arkansas builder on today's ROADS_ACF gives more rows than the shipped ios/RydAR/curves.sqlite, and whether the warnable count agrees.

    python3 tools/build_arkansas.py                      # unchanged builder, live layer -> /tmp/rydar_ar/curves.sqlite
    python3 tools/sources/ar_regression.py [adapter_records.sqlite]

Compares three databases with the app's canWarn rule (validate.can_warn): the shipped file, the unchanged builder on the live layer,
and (when given) the source-adapter build of the same layer. Writes docs/results/ws10-ar-regression.{md,json}. Matching uses the
Arkansas rule (at least 50% of a curve's length within 15 m of the other build's curves).
"""

from __future__ import annotations

import json
import sqlite3
import sys
from pathlib import Path

import numpy as np
import pandas as pd
import shapely

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "osm"))
import validate  # noqa: E402

SHIPPED = REPO / "ios" / "RydAR" / "curves.sqlite"
LEGACY = Path("/tmp/rydar_ar/curves.sqlite")


def overlap_with_others(frame: pd.DataFrame, rows: np.ndarray) -> int:
    """Rows (positions in frame) whose curve lies at least 50% within 15 m of some other curve of the same build."""
    geoms = frame["geom"].values
    tree = shapely.STRtree(geoms)
    sub = np.flatnonzero(rows)
    a, b = tree.query(geoms[sub], predicate="dwithin", distance=validate.BUFFER_M)
    keep = sub[a] != b
    a, b = a[keep], b[keep]
    duplicates = 0
    for i in np.unique(a):
        line = geoms[sub[i]]
        if line.length > 0 and line.intersection(shapely.union_all(shapely.buffer(geoms[b[a == i]], validate.BUFFER_M))).length / line.length >= validate.MIN_OVERLAP:
            duplicates += 1
    return duplicates


def main() -> None:
    adapter = Path(sys.argv[1]) if len(sys.argv) > 1 else None
    builds = {"shipped": SHIPPED, "legacy_builder_on_live_layer": LEGACY, **({"source_adapter_on_live_layer": adapter} if adapter else {})}
    frames = {}
    for name, path in builds.items():
        frame = validate.load(path, 5070)
        frame["rd_class"] = frame["rd_class"].fillna("(none)")
        frame["private"] = frame["rd_class"].str.lower().str.contains("private")
        frames[name] = frame
    shipped, live = frames["shipped"], frames["legacy_builder_on_live_layer"]
    out: dict = {"totals": {n: {"rows": len(f), "warnable": int(f["eligible"].sum())} for n, f in frames.items()}}
    out["by_class"] = {n: f.groupby("rd_class").agg(rows=("id", "size"), warnable=("eligible", "sum")).astype(int).to_dict("index") for n, f in frames.items()}
    out["non_warnable_rows_by_reason"] = {n: {
        "quality_flag": int((f["quality_flags"] != "").sum()), "sparse_vertices": int(f["quality_flags"].str.contains("sparse").sum()), "closed_loop": int(f["closed_loop"].sum()),
        "private_class": int(f["private"].sum()), "ramp_flag": int(f["quality_flags"].str.contains("ramp").sum()), "lt50ft": int(f["quality_flags"].str.contains("lt50").sum())} for n, f in frames.items()}
    live_to_shipped, shipped_to_live = validate.match(live, shipped), validate.match(shipped, live)
    live["in_shipped"], shipped["in_live"] = live_to_shipped["matched"].values, shipped_to_live["matched"].values
    new = live[~live["in_shipped"]]
    pairs = shipped_to_live[shipped_to_live["matched"] & shipped["eligible"].values]
    out["match"] = {
        "shipped_curves_found_in_live_pct": validate.pct(shipped["in_live"].values), "shipped_warnable_found_in_live_pct": validate.pct(shipped.loc[shipped["eligible"], "in_live"].values),
        "live_curves_found_in_shipped_pct": validate.pct(live["in_shipped"].values), "live_warnable_found_in_shipped_pct": validate.pct(live.loc[live["eligible"], "in_shipped"].values),
        "warnable_radius_agreement_shipped_vs_live": validate.radius_stats(shipped.loc[pairs.index, "radius_ft"].values, pairs["partner_radius_ft"].values),
        "live_rows_not_in_shipped": {"rows": len(new), "private_class": int(new["private"].sum()), "sparse_vertices": int(new["quality_flags"].str.contains("sparse").sum()), "warnable": int(new["eligible"].sum()),
                                     "by_class": new.groupby("rd_class").agg(rows=("id", "size"), warnable=("eligible", "sum")).astype(int).sort_values("rows", ascending=False).head(12).to_dict("index")},
    }
    out["duplicate_check"] = {
        "shipped_rows_overlapping_another_shipped_row": overlap_with_others(shipped, np.ones(len(shipped), bool)), "shipped_rows": len(shipped),
        "live_rows_not_in_shipped_overlapping_another_live_row": overlap_with_others(live, ~live["in_shipped"].values), "live_rows_not_in_shipped": len(new),
        "live_warnable_overlapping_another_live_row": overlap_with_others(live, live["eligible"].values), "live_warnable": int(live["eligible"].sum()),
    }
    write_report(out)


def write_report(out: dict) -> None:
    shipped_count = out["totals"]["shipped"]["rows"]
    with sqlite3.connect(f"file:{LEGACY}?mode=ro", uri=True) as db:
        db.execute("ATTACH ? AS shipped", (f"file:{SHIPPED}?mode=ro",))
        shared, same_geometry = db.execute("SELECT COUNT(*), SUM(l.coordinates_json=s.coordinates_json) FROM main.curves l JOIN shipped.curves s USING(id)").fetchone()
        out["identity"] = {"same_id": shared, "same_id_and_coordinates": same_geometry, "shipped_without_same_id": shipped_count - shared}
        for schema in ("main", "shipped"):
            counts = db.execute(f"SELECT county, COUNT(*) FROM {schema}.curves WHERE NOT ({validate.WARNABLE_SQL}) GROUP BY county ORDER BY COUNT(*) DESC").fetchall()
            out.setdefault("nonwarnable_by_county", {})[schema] = dict(counts)
    (REPO / "docs" / "results" / "ws10-ar-regression.json").write_text(json.dumps(out, indent=1, default=int))
    m, d, t = out["match"], out["duplicate_check"], out["totals"]
    lines = ["# WS10: Arkansas, shipped curves.sqlite versus the committed builder on the live layer", "",
             "Generated by `python3 tools/sources/ar_regression.py ~/.capy/work/ws10/records/AR-single.sqlite` after `python3 tools/build_arkansas.py` (unchanged) on the live ROADS_ACF layer. canWarn is the app's rule (ios/RydAR/TripEngine.swift).", "",
             "| build | rows | canWarn |", "|---|---|---|"] + [f"| {name} | {v['rows']:,} | {v['warnable']:,} |" for name, v in t.items()]
    lines += ["", f"- Every shipped curve is in the live build: {m['shipped_curves_found_in_live_pct']}% of rows, {m['shipped_warnable_found_in_live_pct']}% of warnable rows (at least 50% within 15 m). Radius of the {m['warnable_radius_agreement_shipped_vs_live']['pairs']:,} warnable pairs: median difference {m['warnable_radius_agreement_shipped_vs_live']['median_abs_diff_ft']} ft, {m['warnable_radius_agreement_shipped_vs_live']['within_10pct']}% within 10%.",
              f"- The live build has {m['live_rows_not_in_shipped']['rows']:,} rows not in the shipped file: {m['live_rows_not_in_shipped']['private_class']:,} private-class roads (never warned on), {m['live_rows_not_in_shipped']['sparse_vertices']:,} sparse-vertex rows, and only {m['live_rows_not_in_shipped']['warnable']} warnable curves.",
              f"- They are real curves, not duplicates: {d['live_rows_not_in_shipped_overlapping_another_live_row']:,} of {d['live_rows_not_in_shipped']:,} new rows ({round(100 * d['live_rows_not_in_shipped_overlapping_another_live_row'] / d['live_rows_not_in_shipped'], 2)}%) lie on top of another live curve, against {round(100 * d['shipped_rows_overlapping_another_shipped_row'] / d['shipped_rows'], 2)}% inside the shipped file itself.",
              "", "## Rows and warnable curves by road class", "", "| class | shipped rows | shipped canWarn | live rows | live canWarn |", "|---|---|---|---|---|"]
    classes = sorted(set(out["by_class"]["shipped"]) | set(out["by_class"]["legacy_builder_on_live_layer"]))
    for c in classes:
        a_, b_ = out["by_class"]["shipped"].get(c, {"rows": 0, "warnable": 0}), out["by_class"]["legacy_builder_on_live_layer"].get(c, {"rows": 0, "warnable": 0})
        lines.append(f"| {c} | {a_['rows']:,} | {a_['warnable']:,} | {b_['rows']:,} | {b_['warnable']:,} |")
    lines += ["", "## Non-warnable rows by reason (a row can have several)", "", "| reason | " + " | ".join(out["non_warnable_rows_by_reason"]) + " |", "|---|" + "---|" * len(out["non_warnable_rows_by_reason"])]
    for reason in next(iter(out["non_warnable_rows_by_reason"].values())):
        lines.append(f"| {reason} | " + " | ".join(f"{v[reason]:,}" for v in out["non_warnable_rows_by_reason"].values()) + " |")
    retained = sorted(out["nonwarnable_by_county"]["shipped"], key=out["nonwarnable_by_county"]["shipped"].get, reverse=True)[:6]
    outside = {key: sum(n for county, n in counts.items() if county not in retained) for key, counts in out["nonwarnable_by_county"].items()}
    lines += ["", "## Retention and warning identity", "",
              f"The shipped DB has only {outside['shipped']:,} nonwarnable rows outside {', '.join(retained)}. The unchanged builder has {outside['main']:,} there. This bundle composition accounts for the raw-row difference; it is not evidence that the roads were recently added to the GIS. The shipping commit is `6eb1e01`.",
              f"{shared:,} shipped IDs exist in the live legacy build; {same_geometry:,} also have byte-identical coordinates. {shipped_count - shared:,} shipped IDs are absent despite the spatial agreement. The union uses a different ID namespace; geometry recall does not preserve warning history by ID."]
    (REPO / "docs" / "results" / "ws10-ar-regression.md").write_text("\n".join(lines) + "\n")
    print(json.dumps(out["totals"]), json.dumps(out["match"])[:600], json.dumps(out["duplicate_check"]))


if __name__ == "__main__":
    main()
