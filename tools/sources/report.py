"""docs/results/authoritative-road-inventories.{md,json} from the committed per-state summaries (data/sources/results/<ST>.json).

    python3 tools/sources/report.py

Every number is read from those files or from docs/data-sources/{states,national}.json; none is typed in here.
"""

from __future__ import annotations

import json
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
sys.path.insert(0, str(HERE.parent / "osm"))
import states  # noqa: E402

RESULTS = REPO / "data" / "sources" / "results"
SOURCES = REPO / "docs" / "data-sources"
MI_KM = 1.609344
AR_LEVEL = {"surface_known_share_pct": 75.0, "coverage_vs_hpms": 0.9, "vertices_per_km": 15.0}


def load_research() -> dict:
    rows = json.loads((SOURCES / "states.json").read_text())["states"]
    national = json.loads((SOURCES / "national.json").read_text())["hpms"]["by_state_2024"]["states"]
    return {r["state"]: {"row": r, "hpms_all_miles": (national.get(r["state"]) or {}).get("all_miles")} for r in rows}


def layer(build: dict, name: str) -> dict:
    return next((row for row in build.get("conflation") or [] if row["layer"] == name), {})


def row_for(code: str, summary: dict, research: dict) -> dict:
    build, validation, pack = summary["build"], summary.get("validation") or {}, summary.get("pack") or {}
    vs_single = (validation.get("union_vs_single_source") or {}).get("app_eligible_both", {})
    vs_osm = (validation.get("union_vs_osm") or {}).get("app_eligible_both", {})
    vs_osm_all = (validation.get("union_vs_osm") or {}).get("a_eligible_vs_b_all", {})
    by_source = summary["flags"]["warnable_by_source"]
    hpms_miles = research[code]["hpms_all_miles"]
    coverage = round(build["way_km"] / (hpms_miles * MI_KM), 3) if hpms_miles else None
    row = {
        "state": code, "name": states.STATES[code][0], "research_tier": research[code]["row"].get("tier"),
        "primary_source": build["primary"], "sources": [f"{s['name']} ({s['role']}, {s.get('license_class')})" for s in build.get("sources", [])],
        "redistribution": build.get("redistribution"), "fallbacks": build.get("fallbacks"),
        "build_seconds": summary["stages"].get("build", {}).get("seconds"), "road_km": round(build["way_km"], 1), "road_features": build["ways"],
        "vertices_per_km": build.get("vertices_per_km"), "coverage_vs_hpms": coverage,
        "curves": build["curves"], "curves_warnable": summary["flags"]["warnable"],
        "eligible_official": by_source.get("official", {}).get("warnable"), "eligible_hpms": by_source.get("hpms", {}).get("warnable"),
        "eligible_osm_only": by_source.get("osm", {}).get("warnable"), "by_source": by_source,
        "eligible_other": sum(v["warnable"] for k, v in by_source.items() if k not in ("official", "hpms", "osm")),
        "peak_rss_mib": build.get("peak_rss_mib"), "withheld_sources": build.get("withheld_sources", []),
        "tiger_county_vintage_exceptions": build.get("tiger_county_vintage_exceptions", {}),
        "single_source_eligible": summary["flags"].get("single_source_warnable"), "osm_baseline_eligible": vs_osm.get("osm_curves"),
        "union_recall_of_single_pct": vs_single.get("single_recalled_by_union_pct"), "union_recall_of_osm_pct": vs_osm.get("osm_recalled_by_union_pct"),
        "union_recall_of_osm_vs_all_union_pct": vs_osm_all.get("osm_recalled_by_union_pct"),
        "union_confirmed_by_osm_pct": vs_osm.get("union_confirmed_by_osm_pct"),
        "km_covered_by_union_pct": {item["layer"]: item["union_covers_pct"] for item in build.get("conflation") or []},
        "layer_order": build.get("layer_order"),
        "radius_median_abs_diff_pct_vs_osm": (vs_osm.get("radius_agreement") or {}).get("median_abs_diff_pct"),
        "radius_within_10pct_vs_osm": (vs_osm.get("radius_agreement") or {}).get("within_10pct"),
        "radius_median_abs_diff_pct_vs_single": (vs_single.get("radius_agreement") or {}).get("median_abs_diff_pct"),
        "pack_curves": pack.get("curves"), "pack_bytes": pack.get("bytes"),
        "surface_known_share_pct": summary["flags"].get("surface_known_share_pct"), "surface_km_pct_final": build.get("surface_pct_km_final"),
        "curve_inventory": summary.get("curve_inventory"),
    }
    reasons = []
    if (row["surface_known_share_pct"] or 0) < AR_LEVEL["surface_known_share_pct"]:
        reasons.append(f"surface known on only {row['surface_known_share_pct']}% of curves")
    if coverage is not None and coverage < AR_LEVEL["coverage_vs_hpms"]:
        reasons.append(f"union covers {round(100 * coverage)}% of HPMS public-road km")
    if (row["vertices_per_km"] or 0) < AR_LEVEL["vertices_per_km"]:
        reasons.append(f"only {row['vertices_per_km']} vertices/km")
    if row["redistribution"] == "restricted":
        reasons.append("an input license forbids redistribution")
    elif row["redistribution"] == "unclear":
        reasons.append("an input license is unstated (see sources table)")
    row["arkansas_level"] = not reasons
    row["gaps_vs_arkansas_level"] = reasons
    return row


def main() -> None:
    research = load_research()
    rows = [row_for(code, json.loads((RESULTS / f"{code}.json").read_text()), research) for code in states.STATES if (RESULTS / f"{code}.json").exists()]
    missing = [c for c in states.STATES if not (RESULTS / f"{c}.json").exists()]
    keys = ("curves", "curves_warnable", "eligible_official", "eligible_hpms", "eligible_osm_only", "eligible_other", "single_source_eligible", "road_km")
    totals = {k: sum(r[k] or 0 for r in rows) for k in keys}
    out = {"generated_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "arkansas_level_definition": AR_LEVEL, "states_built": len(rows),
           "states_missing": missing, "totals": totals, "states": rows}
    (REPO / "docs" / "results" / "authoritative-road-inventories.json").write_text(json.dumps(out, indent=1))

    def f(v, nd=1):
        return "-" if v is None else (f"{v:,.{nd}f}" if isinstance(v, float) else f"{v:,}" if isinstance(v, int) else str(v))

    lines = ["# WS10: conflated union road network and curves, 50 states + DC", "",
             f"Generated {out['generated_utc']} by `python3 tools/sources/report.py` from `data/sources/results/<ST>.json`. Machine-readable copy: `authoritative-road-inventories.json`.", "",
             f"States built: {len(rows)} of 51. Missing: {', '.join(missing) or 'none'}.", "",
             f"Totals for these records: {f(totals['curves'])} curves, {f(totals['curves_warnable'])} warnable (official {f(totals['eligible_official'])}, HPMS {f(totals['eligible_hpms'])}, OSM {f(totals['eligible_osm_only'])}, other layers including TIGER {f(totals['eligible_other'])}). WS11 builds the packs from the records.", "",
             "## Conflation rules", "",
             "Configured official centerlines take priority. The per-state source table lists the other layers actually used, including Census TIGER/Line 2025 roads (public domain) where available. "
             "HPMS-primary states rank the denser of HPMS and OSM first. Every road of every layer is sampled every 30 m; a sample is covered when a road already kept lies within 15 m and its direction "
             "agrees within 30 degrees (direction only, so opposite-direction duplicates and the twin carriageways of divided roads along a kept road count as covered). A way with no covered sample is kept whole, "
             "a fully covered way is dropped, and a partly covered way keeps only its uncovered runs of at least 60 m (runs extend half a step into the covered part so pieces still join). "
             "Official layers always rank ahead of derived ones; among HPMS and OSM, ways whose mean vertex spacing is above 25 m (the detector's sparse flag) rank after the dense ways of every derived layer. "
             "Unknown surface is filled from every layer (HPMS surface overrides an OSM tag on OSM-geometry ways). The curve detector then runs on the conflated network, and each curve carries its road's layer in `curve_extra.source`.", "",
             "## Per-state table", "",
             "Warnable = the app's canWarn rule (no quality flag, not a closed loop, radius at least 50 ft, road class not private or ramp, design not a ramp). Recall columns use the Arkansas match rule (at least 50% of a curve's length within 15 m of the other build's curves) on eligible curves of both builds: \"recall of single\" is the share of the previous single-source build's eligible curves also found in the union; \"recall of OSM\" the same against an OSM-only build (validation states only). \"Km covered\" is the share of each layer's road length that the union covers (kept or covered by a higher-ranked road).", "",
             "| state | tier | primary | redistribution | build s | curves | warnable | official | HPMS | OSM-only | single-source warnable | OSM warnable | recall of single % | recall of OSM % | km covered % | vert/km | radius med % vs OSM | surface known % |",
             "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|"]
    for r in rows:
        covered = ", ".join(f"{k} {v}" for k, v in r["km_covered_by_union_pct"].items())
        lines.append(f"| {r['state']} | {r['research_tier']} | {r['primary_source']} | {r['redistribution']} | {f(r['build_seconds'], 0)} | {f(r['curves'])} | {f(r['curves_warnable'])} | {f(r['eligible_official'])} | {f(r['eligible_hpms'])} | {f(r['eligible_osm_only'])} | "
                     f"{f(r['single_source_eligible'])} | {f(r['osm_baseline_eligible'])} | {f(r['union_recall_of_single_pct'])} | {f(r['union_recall_of_osm_pct'])} | {covered} | {f(r['vertices_per_km'])} | {f(r['radius_median_abs_diff_pct_vs_osm'])} | {f(r['surface_known_share_pct'])} |")
    lines += ["", "## Tier after conflation", "",
              f"Arkansas level here means surface known on at least {AR_LEVEL['surface_known_share_pct']:.0f}% of curves, the union covering at least {round(100 * AR_LEVEL['coverage_vs_hpms'])}% of the HPMS public-road length, at least {AR_LEVEL['vertices_per_km']:.0f} vertices per km, and redistributable licenses on every input.", ""]
    ok = [r["state"] for r in rows if r["arkansas_level"]]
    lines.append(f"At Arkansas level ({len(ok)}): {', '.join(ok) or 'none'}.")
    lines += ["", "| state | tier before | what falls short |", "|---|---|---|"]
    for r in rows:
        if not r["arkansas_level"]:
            lines.append(f"| {r['state']} | {r['research_tier']} | {'; '.join(r['gaps_vs_arkansas_level'])} |")
    inventory = [r for r in rows if r["curve_inventory"]]
    if inventory:
        lines += ["", "## Check against official curve inventories", "", "| state | inventory | union curves | inventory curves | union recalled by inventory % | inventory confirmed by union % | radius median abs diff % | within 10% | within 20% |", "|---|---|---|---|---|---|---|---|---|"]
        for r in inventory:
            c = r["curve_inventory"]
            both = c.get("app_eligible_both", c)
            radius = both.get("radius_agreement", {})
            lines.append(f"| {r['state']} | {c.get('inventory')} | {f(both.get('ours_curves'))} | {f(both.get('inventory_curves'))} | {f(both.get('ours_recalled_by_inventory_pct'))} | {f(both.get('inventory_confirmed_by_ours_pct'))} | {f(radius.get('median_abs_diff_pct'))} | {f(radius.get('within_10pct'))} | {f(radius.get('within_20pct'))} |")
    lines += ["", "## Sources, licenses and fallbacks per state", "", "| state | datasets | redistribution | surface fills used |", "|---|---|---|---|"]
    for r in rows:
        used = json.dumps(r["fallbacks"], separators=(",", ":")) if r["fallbacks"] else "none"
        lines.append(f"| {r['state']} | {'; '.join(r['sources'])} | {r['redistribution']} | {used} |")
    (REPO / "docs" / "results" / "authoritative-road-inventories.md").write_text("\n".join(lines) + "\n")
    print(len(rows), "states")


if __name__ == "__main__":
    main()
