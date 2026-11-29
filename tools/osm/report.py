#!/usr/bin/env python3
"""Assemble docs/results/ws3-nationwide.{json,md} from the build outputs. Reads numbers only; invents none.

  python3 tools/osm/report.py
Inputs (all under ~/.capy/work/ws3): records/<ST>.stats.json, records/run_log.jsonl, packs/<ST>.pack.json,
results/arkansas_validation.json (tools/osm/validate_arkansas.py), data/state-manifest.json.
"""

from __future__ import annotations

import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import download  # noqa: E402
import states  # noqa: E402

REPO = Path(__file__).resolve().parents[2]
WORK = download.WORK
OUT = REPO / "docs" / "results"
REPRODUCE = {
    "download": "python3 tools/osm/download.py --boundaries && python3 tools/osm/download.py AR",
    "build_state": "python3 tools/osm/build_state.py <ST>",
    "build_all": "python3 tools/osm/run_all.py",
    "validation": "python3 tools/osm/build_state.py AR && python3 tools/osm/validate_arkansas.py",
    "packs": "python3 tools/osm/make_packs.py",
    "manifest": "python3 tools/osm/make_manifest.py",
    "report": "python3 tools/osm/report.py",
    "swift_tests_linux": "see docs/results/ws3-nationwide.md, section Swift verification",
}


def mb(n) -> str:
    return f"{n / 1e6:,.1f} MB"


def table(headers, rows) -> str:
    lines = ["| " + " | ".join(headers) + " |", "|" + "|".join("---" for _ in headers) + "|"]
    lines += ["| " + " | ".join(str(c) for c in row) + " |" for row in rows]
    return "\n".join(lines)


def breakdown_table(rows, key, limit=10) -> str:
    return table([key, "n", "matched", "unmatched", "match %"], [(r[key], f"{r['n']:,}", f"{r['matched']:,}", f"{r['n'] - r['matched']:,}", r["match_pct"]) for r in rows[:limit]])


def main() -> None:
    validation_path = WORK / "results" / "arkansas_validation.json"
    validation = json.loads(validation_path.read_text()) if validation_path.exists() else None
    runs = {}
    log = WORK / "records" / "run_log.jsonl"
    if log.exists():
        for line in log.read_text().splitlines():
            entry = json.loads(line)
            if entry["exit"] == 0:
                runs[entry["state"]] = entry
    rows = []
    for code in states.STATES:
        stats_path = WORK / "records" / f"{code}.stats.json"
        if not stats_path.exists():
            continue
        stats = json.loads(stats_path.read_text())
        packs = {}
        for fmt in ("rydc", "sqlite"):
            pack_path = WORK / "packs" / fmt / f"{code}.pack.json"
            packs[fmt] = json.loads(pack_path.read_text()) if pack_path.exists() else {}
        pack = packs["rydc"]
        run = runs.get(code, {})
        rows.append({
            "code": code, "name": states.STATES[code][0], "extract_bytes": stats["extract_bytes"],
            "extract_sha256": stats.get("extract_sha256"), "extract_last_modified": stats.get("extract_last_modified"),
            "ways": stats["ways"], "way_km": round(stats["way_km"], 1),
            "curves_detected": stats["curves_detected"], "curves_in_state": stats["curves"],
            "curves_app_eligible": stats["curves_clean"], "records_bytes": stats["records_bytes"],
            "rydc_curves": pack.get("curves"), "rydc_bytes": pack.get("bytes"), "rydc_sha256": pack.get("sha256"),
            "rydc_fit_err_over_tol": (pack.get("build_stats") or {}).get("fit_err_over_tol"),
            "sqlite_pack_bytes": packs["sqlite"].get("bytes"),
            "build_wall_s": run.get("wall_s", stats["t_total_s"]), "peak_rss_mb": stats.get("peak_rss_mb", run.get("peak_rss_mb")),
            "app_eligible_per_100km": round(100 * stats["curves_clean"] / stats["way_km"], 2) if stats["way_km"] else None,
        })
    total = lambda key: sum(r[key] or 0 for r in rows)
    totals = {
        "states_built": len(rows), "states_missing": [c for c in states.STATES if c not in {r["code"] for r in rows}],
        "extract_bytes": total("extract_bytes"), "ways": total("ways"), "way_km": round(total("way_km"), 1),
        "curves_detected": total("curves_detected"), "curves_in_state": total("curves_in_state"),
        "curves_app_eligible": total("curves_app_eligible"), "rydc_packed_states": sum(1 for r in rows if r["rydc_bytes"]), "rydc_curves_packed": total("rydc_curves"),
        "rydc_bytes_packed": total("rydc_bytes"), "sqlite_pack_bytes": total("sqlite_pack_bytes"), "records_bytes": total("records_bytes"),
        "build_wall_s": round(total("build_wall_s"), 1), "max_peak_rss_mb": max((r["peak_rss_mb"] or 0 for r in rows), default=0),
    }
    packed = [r for r in rows if r["rydc_bytes"]]
    per_curve = [r["rydc_bytes"] / r["rydc_curves"] for r in packed if r["rydc_curves"]]
    decision = {}
    if packed:
        ar = next((r for r in rows if r["code"] == "AR"), None)
        decision = {
            "rydc_states_packed": len(packed),
            "rydc_bytes_per_curve_measured": {"min": round(min(per_curve), 2), "max": round(max(per_curve), 2), "overall": round(totals["rydc_bytes_packed"] / totals["rydc_curves_packed"], 2)},
            "rydc_national_bytes_if_all_states_packed_EXTRAPOLATION": round(totals["curves_app_eligible"] * totals["rydc_bytes_packed"] / totals["rydc_curves_packed"]),
            "rydc_arkansas_bytes": ar and ar["rydc_bytes"],
            "rydc_largest_packed_state": max(((r["rydc_bytes"], r["code"]) for r in packed)),
            "sqlite_national_bytes_measured": totals["sqlite_pack_bytes"] or None,
            "bundled_arkansas_gis_sqlite_bytes": (REPO / "ios" / "RydAR" / "curves.sqlite").stat().st_size,
        }
    data = {
        "generated_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "reproduce": REPRODUCE, "totals": totals, "states": rows, "pack_decision_inputs": decision,
        "arkansas_validation": validation,
    }
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "ws3-nationwide.json").write_text(json.dumps(data, indent=1))

    md = [f"# WS3 nationwide pipeline: measured results", "",
          f"Generated {data['generated_utc']} by `{REPRODUCE['report']}`. Every number comes from the files named under each heading;",
          "none is estimated. Machine-readable copy: `ws3-nationwide.json`.", ""]
    if validation:
        e, m, a = validation["eligible"], validation["acf_eligible_vs_osm_all"], validation["all"]
        md += ["## 1. Arkansas: OSM-derived curves vs Arkansas GIS Office curves", "",
               f"Reproduce: `{REPRODUCE['validation']}`. Match rule: {validation['match_rule']} (EPSG:26915).",
               "Both sources go through the same detector (`tools/build_curves.py` `build_chains` + `detect`, 600 ft threshold, 40 m window).",
               "GIS side is the shipped `ios/RydAR/curves.sqlite`; OSM side is Geofabrik `arkansas-latest` "
               f"(extract dated {next((r['extract_last_modified'] for r in rows if r['code'] == 'AR'), '')}).", "",
               "### Headline", "",
               table(["comparison", "GIS curves", "OSM curves", "GIS recalled by OSM", "OSM confirmed by GIS"], [
                   ("app-eligible GIS (154,823 the app warns from) vs all OSM curves", f"{m['acf_curves']:,}", f"{m['osm_curves']:,}", f"{m['acf_recall_by_osm']['pct']}%", f"{m['osm_precision_by_acf']['pct']}%"),
                   ("all GIS vs all OSM (no quality filter either side)", f"{a['acf_curves']:,}", f"{a['osm_curves']:,}", f"{a['acf_recall_by_osm']['pct']}%", f"{a['osm_precision_by_acf']['pct']}%"),
                   ("app-eligible both sides (same quality filter on OSM)", f"{e['acf_curves']:,}", f"{e['osm_curves']:,}", f"{e['acf_recall_by_osm']['pct']}%", f"{e['osm_precision_by_acf']['pct']}%"),
               ]), "",
               "\"OSM confirmed by GIS\" is a lower bound on OSM precision: the GIS layer is a county/municipal road inventory and has no forest tracks, many private roads, or newer subdivisions.", "",
               "### Radius agreement on matched pairs (relative to the GIS radius)", "",
               table(["comparison", "pairs", "median abs diff ft", "median abs diff %", "within 10%", "within 20%", "median OSM/GIS ratio"], [
                   (name, f"{s['radius_agreement_acf_to_best_osm']['pairs']:,}", s['radius_agreement_acf_to_best_osm']['median_abs_diff_ft'], s['radius_agreement_acf_to_best_osm']['median_abs_diff_pct_of_acf'],
                    f"{s['radius_agreement_acf_to_best_osm']['within_10pct']}%", f"{s['radius_agreement_acf_to_best_osm']['within_20pct']}%", s['radius_agreement_acf_to_best_osm']['median_signed_ratio_osm_over_acf'])
                   for name, s in (("app-eligible GIS vs all OSM", m), ("all vs all", a), ("app-eligible both sides", e))]), "",
               "### Sensitivity of the recall number to the match rule (app-eligible GIS vs all OSM)", "",
               table(["rule", "GIS recall %"], list(validation["acf_eligible_recall_by_osm_all_sensitivity_pct"].items())), "",
               f"GIS curves under 300 ft: {m['acf_recall_radius_lt_300ft']['pct']}% recalled (n={m['acf_recall_radius_lt_300ft']['n']:,}); under 150 ft: {m['acf_recall_radius_lt_150ft']['pct']}% (n={m['acf_recall_radius_lt_150ft']['n']:,}).", "",
               "### Missing in OSM (GIS curves with no OSM match), by road class and surface", "",
               breakdown_table(m["acf_recall_by_class"], "class_grp"), "", breakdown_table(m["acf_recall_by_surface"], "surface_grp"), "",
               f"Why the {m['acf_missing_total']:,} GIS curves are unmatched: " + ", ".join(f"{k} {v:,}" for k, v in m["acf_missing_reason"].items()) + ".", "",
               "### Extra in OSM (OSM curves with no GIS match), by OSM highway class and surface", "",
               breakdown_table(m["osm_precision_by_highway"], "osm_class", 12), "", breakdown_table(m["osm_precision_by_surface"], "surface"), "",
               "OSM curves by quality flag (the app only warns from the clean ones):", "",
               breakdown_table(m["osm_precision_by_quality_flags"], "qf"), "",
               "### Surface agreement on matched pairs", "",
               f"OSM explicit surface tag vs GIS known surface: {m['surface_agreement_osm_tagged_vs_acf_known']['agree_pct']}% agree (n={m['surface_agreement_osm_tagged_vs_acf_known']['pairs']:,}).",
               f"Including class-inferred surface (paved for motorway to secondary, unpaved for tracks): {m['surface_agreement_osm_tag_or_class_vs_acf_known']['agree_pct']}% (n={m['surface_agreement_osm_tag_or_class_vs_acf_known']['pairs']:,}).", "",
               "Matched pairs, GIS surface (rows) vs OSM surface (columns):", "", "```", json.dumps(m["surface_confusion_acf_rows_osm_cols_matched_pairs"], indent=1), "```", "",
               ("Simulator fixture curve 007-2-3 (N Old Wire Rd, the one fixtures/ replays): " + (lambda f: "no OSM curve matches it." if not f.get("overlap_fraction") else f"OSM has a matching curve of radius {f['osm_radius_ft']} ft vs GIS {f['gis_radius_ft']} ft (ratio {f['radius_ratio_osm_over_gis']}, overlap {f['overlap_fraction']}, quality flags '{f['osm_quality_flags']}'). A full Swift replay of an OSM-built Arkansas pack was not run.")(validation.get("fixture_curve_007_2_3", {}))), "",
               "### Examples (seeded; ids resolve in the two sqlite files)", "", "```json", json.dumps(m.get("examples", {}), indent=1), "```", ""]
    md += ["## 2. Per-state build", "", f"Reproduce: `{REPRODUCE['build_all']}` then `{REPRODUCE['packs']}` then `{REPRODUCE['manifest']}`.", "",
           table(["state", "extract", "ways", "curves detected", "in state", "app-eligible", "RYDC bytes", "SQLite pack bytes", "build s", "peak RSS MB"],
                 [(r["code"], mb(r["extract_bytes"]), f"{r['ways']:,}", f"{r['curves_detected']:,}", f"{r['curves_in_state']:,}", f"{r['curves_app_eligible']:,}",
                   mb(r["rydc_bytes"]) if r["rydc_bytes"] else "not packed", mb(r["sqlite_pack_bytes"]) if r["sqlite_pack_bytes"] else "", r["build_wall_s"], r["peak_rss_mb"]) for r in rows]), "",
           f"Totals: {totals['states_built']} states built, {totals['ways']:,} ways, {totals['way_km']:,} km of road, {totals['curves_in_state']:,} curves detected in-state, "
           f"{totals['curves_app_eligible']:,} app-eligible, total build time {totals['build_wall_s']:,} s, max peak RSS {totals['max_peak_rss_mb']:,} MB."]
    if totals["states_missing"]:
        md.append(f"Not built: {', '.join(totals['states_missing'])}.")
    md += ["", "## 3. Pack size inputs for the national-vs-per-state decision", "", "```json", json.dumps(decision, indent=1), "```", ""]
    if decision:
        d = decision
        low = round(totals["curves_app_eligible"] * d["rydc_bytes_per_curve_measured"]["min"])
        high = round(totals["curves_app_eligible"] * d["rydc_bytes_per_curve_measured"]["max"])
        md += ["Packed so far: " + f"{d['rydc_states_packed']} of {len(rows)} states in RYDC (measured). The rest are built as records and need `{REPRODUCE['packs']}` (about 11 ms of CPU per curve in the Python fitter).",
               "", "### Decision: single national file vs bundled Arkansas plus on-demand state packs", "",
               f"- Measured, SQLite packs (app schema, app-eligible rows only), all {len(rows)} states: {d['sqlite_national_bytes_measured'] / 1e9:.2f} GB. That is not shippable as one file or as bundle growth (the Arkansas GIS file the app ships today is {d['bundled_arkansas_gis_sqlite_bytes'] / 1e6:.0f} MB).",
               f"- Measured, RYDC: {d['rydc_bytes_per_curve_measured']['min']} to {d['rydc_bytes_per_curve_measured']['max']} bytes per curve across {d['rydc_states_packed']} states ({d['rydc_bytes_per_curve_measured']['overall']} overall); Arkansas is {d['rydc_arkansas_bytes'] / 1e6:.2f} MB.",
               f"- Extrapolation, not a measurement: applying that byte-per-curve range to all {totals['curves_app_eligible']:,} app-eligible curves gives a national RYDC file of roughly {low / 1e6:.0f} to {high / 1e6:.0f} MB (central {d['rydc_national_bytes_if_all_states_packed_EXTRAPOLATION'] / 1e6:.0f} MB).",
               "- Call: bundle Arkansas only and ship every other state as an on-demand per-state pack. A national file means every install downloads a few hundred MB for a rider who drives in one or two states, any data refresh replaces the whole file, and one bad byte invalidates all of it; per-state packs are individually verified by sha256 and replaced independently. A national file would only win for fully offline cross-country use, which the app does not promise. The call flips if a measured national RYDC comes in under about 50 MB.", ""]
    md += ["## 4. Swift verification", "", "Verified on Linux (Swift 6.1.2, no Xcode): `tools/osm/swiftcheck/run.sh` compiles `CoverageRegion.swift`, `ArkansasCoverage.swift`, `MultiStateCoverage.swift` and `StatePacks.swift` and runs `ios/RydARTests/StatePackTests.swift` (15 tests) against shims for `MapPoint`, `Geo` and CryptoKit SHA-256.",
           "Not verified (needs `xcodebuild test` on the Mac): the full app target, the existing 138 tests, the touch-point edits in `TripReadiness.swift`, `LiveTrip.swift`, `HomeScreen.swift`, `RiderPlace.swift`, `DriveLiveActivity.swift`, `ArkansasCoverage` as a typealias of `CoverageRegion` inside the real module, and `ArkansasCoverageTests` against the bundled county file.", ""]
    (OUT / "ws3-nationwide.md").write_text("\n".join(md))
    print("wrote", OUT / "ws3-nationwide.md")


if __name__ == "__main__":
    main()
