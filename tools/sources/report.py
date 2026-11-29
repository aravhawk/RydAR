"""docs/results/ws10-authoritative.{md,json} from the committed per-state summaries (data/sources/results/<ST>.json).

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


def row_for(code: str, summary: dict, research: dict) -> dict:
    build, validation, pack = summary["build"], summary.get("validation") or {}, summary.get("pack") or {}
    both = validation.get("app_eligible_both", {})
    vs_all = validation.get("a_eligible_vs_b_all", {})
    radius = both.get("radius_agreement", {})
    hpms_miles = research[code]["hpms_all_miles"]
    coverage = round(build["primary_km"] / (hpms_miles * MI_KM), 3) if hpms_miles and build["primary"] not in ("hpms",) else None
    final = build.get("surface_pct_km_final", {})
    row = {
        "state": code, "name": states.STATES[code][0], "research_tier": research[code]["row"].get("tier"),
        "primary_source": build["primary"], "sources": [f"{s['name']} ({s['role']}, {s.get('license_class')})" for s in build.get("sources", [])],
        "redistribution": build.get("redistribution"), "fallbacks": build.get("fallbacks"),
        "build_seconds": summary["stages"].get("build", {}).get("seconds"), "build_total_s": build.get("t_total_s"),
        "road_km": round(build["way_km"], 1), "road_features": build["ways"], "vertices_per_km": build.get("vertices_per_km"),
        "coverage_vs_hpms": coverage,
        "curves_detected": build["curves_detected"], "curves": build["curves"], "curves_app_eligible": build["curves_clean"],
        "pack_curves": pack.get("curves"), "pack_bytes": pack.get("bytes"),
        "osm_curves_total": validation.get("osm_curves_total"), "osm_curves_app_eligible": both.get("osm_curves"),
        "auth_recalled_by_osm_pct": both.get("authoritative_recalled_by_osm_pct", both.get("hpms_recalled_by_osm_pct")),
        "osm_confirmed_by_auth_pct": both.get("osm_confirmed_by_authoritative_pct", both.get("osm_confirmed_by_hpms_pct")),
        "auth_recalled_by_osm_all_pct": vs_all.get("authoritative_recalled_by_osm_pct", vs_all.get("hpms_recalled_by_osm_pct")),
        "osm_all_confirmed_by_auth_pct": vs_all.get("osm_confirmed_by_authoritative_pct", vs_all.get("osm_confirmed_by_hpms_pct")),
        "radius_pairs": radius.get("pairs"), "radius_median_abs_diff_pct": radius.get("median_abs_diff_pct"),
        "radius_median_abs_diff_ft": radius.get("median_abs_diff_ft"),
        "radius_within_10pct": radius.get("within_10pct"), "radius_within_20pct": radius.get("within_20pct"),
        "variant": summary.get("variant", "authoritative-only"),
        "surface_known_share_pct": summary["flags"]["surface_known_share_pct"] if summary.get("variant") else validation.get("surface_known_share_a_pct"),
        "authoritative_only_eligible": (summary.get("authoritative_only") or {}).get("build", {}).get("curves_clean"),
        "osm_surface_known_share_pct": validation.get("surface_known_share_b_pct"),
        "surface_km_pct_final": final, "surface_km_pct_primary": build.get("surface_pct_km_primary"),
        "surface_agreement_with_osm_pct": both.get("surface_agreement_known_both", {}).get("agree_pct"),
        "peak_rss_mb": build.get("peak_rss_mb"),
    }
    reasons = []
    if (row["surface_known_share_pct"] or 0) < AR_LEVEL["surface_known_share_pct"]:
        reasons.append(f"surface known on only {row['surface_known_share_pct']}% of curves")
    if coverage is not None and coverage < AR_LEVEL["coverage_vs_hpms"]:
        reasons.append(f"primary source covers {round(100 * coverage)}% of HPMS public-road km")
    if (row["vertices_per_km"] or 0) < AR_LEVEL["vertices_per_km"]:
        reasons.append(f"only {row['vertices_per_km']} vertices/km")
    if row["redistribution"] == "restricted":
        reasons.append("source license forbids redistribution")
    row["arkansas_level"] = not reasons
    row["gaps_vs_arkansas_level"] = reasons
    return row


def main() -> None:
    research = load_research()
    rows = []
    for code in states.STATES:
        path = RESULTS / f"{code}.json"
        if path.exists():
            rows.append(row_for(code, json.loads(path.read_text()), research))
    missing = [c for c in states.STATES if not (RESULTS / f"{c}.json").exists()]
    totals = {k: sum(r[k] or 0 for r in rows) for k in ("curves", "curves_app_eligible", "pack_curves", "pack_bytes", "road_km")}
    out = {"generated_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "arkansas_level_definition": AR_LEVEL, "states_built": len(rows),
           "states_missing": missing, "totals": totals, "states": rows}
    (REPO / "docs" / "results" / "ws10-authoritative.json").write_text(json.dumps(out, indent=1))

    def f(v, nd=1):
        return "-" if v is None else (f"{v:,.{nd}f}" if isinstance(v, float) else f"{v:,}" if isinstance(v, int) else str(v))

    lines = ["# WS10: authoritative road-centerline builds, 50 states + DC", "",
             f"Generated {out['generated_utc']} by `python3 tools/sources/report.py` from `data/sources/results/<ST>.json`. Machine-readable copy: `ws10-authoritative.json`.", "",
             f"States built: {len(rows)} of 51. Missing: {', '.join(missing) or 'none'}.", "",
             f"Totals: {f(totals['curves'])} curves detected, {f(totals['curves_app_eligible'])} app-eligible, {f(totals['pack_curves'])} in RYDC packs ({f(totals['pack_bytes'] / 1e6 if totals['pack_bytes'] else 0)} MB).", "",
             "## Per-state table", "",
             "Match rule: at least 50% of a curve's length within 15 m of the other source's curves, both directions. Columns \"auth recall\" and \"OSM confirm\" use the app-eligible set on both sides (no ramp/closed-loop/under-50-ft curves); \"recall vs all OSM\" compares eligible authoritative curves with every OSM curve (the WS3 Arkansas comparison). Radius agreement is on matched pairs relative to the authoritative radius.", "",
             "| state | tier | primary source | variant | redistribution | build s | curves | eligible | pack | OSM eligible | auth recall % | OSM confirm % | recall vs all OSM % | vert/km | radius med % | within 10% | within 20% | surface known % |",
             "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|"]
    for r in rows:
        lines.append(f"| {r['state']} | {r['research_tier']} | {r['primary_source']} | {r['variant']} | {r['redistribution']} | {f(r['build_seconds'], 0)} | {f(r['curves'])} | {f(r['curves_app_eligible'])} | {f(r['pack_curves'])} | {f(r['osm_curves_app_eligible'])} | {f(r['auth_recalled_by_osm_pct'])} | {f(r['osm_confirmed_by_auth_pct'])} | {f(r['auth_recalled_by_osm_all_pct'])} | {f(r['vertices_per_km'])} | {f(r['radius_median_abs_diff_pct'])} | {f(r['radius_within_10pct'])} | {f(r['radius_within_20pct'])} | {f(r['surface_known_share_pct'])} |")
    lines += ["", "## States at Arkansas level, and states that are not", "",
              f"Arkansas level here means surface known on at least {AR_LEVEL['surface_known_share_pct']:.0f}% of curves (Arkansas ACF measures {next((r['surface_known_share_pct'] for r in rows if r['state'] == 'AR'), '-')}%), the primary source covering at least {round(100 * AR_LEVEL['coverage_vs_hpms'])}% of the HPMS public-road length, at least {AR_LEVEL['vertices_per_km']:.0f} vertices per km, and a redistributable license.", ""]
    ok = [r["state"] for r in rows if r["arkansas_level"]]
    lines.append(f"At Arkansas level ({len(ok)}): {', '.join(ok) or 'none'}.")
    lines += ["", "| state | primary | what falls short |", "|---|---|---|"]
    for r in rows:
        if not r["arkansas_level"]:
            lines.append(f"| {r['state']} | {r['primary_source']} | {'; '.join(r['gaps_vs_arkansas_level'])} |")
    lines += ["", "## Sources, licenses and fallbacks per state", "", "| state | datasets | redistribution | fallbacks used |", "|---|---|---|---|"]
    for r in rows:
        used = json.dumps(r["fallbacks"], separators=(",", ":")) if r["fallbacks"] else "none"
        lines.append(f"| {r['state']} | {'; '.join(r['sources'])} | {r['redistribution']} | {used} |")
    (REPO / "docs" / "results" / "ws10-authoritative.md").write_text("\n".join(lines) + "\n")
    print(len(rows), "states")


if __name__ == "__main__":
    main()
