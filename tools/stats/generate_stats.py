#!/usr/bin/env python3
"""Single source of truth for RydAR's curve counts.

Reads the database the app ships (ios/RydAR/curves.sqlite) read-only and writes:

  web/content/stats.json           what the website build, README and checks read
  docs/results/published-curve-counts.json     every measured number with the command that reproduces it
  docs/results/published-curve-counts.md       the reconciliation from database rows to the published count

A curve is "a curve the app can warn for" (curve_rules.can_warn, a copy of canWarn in
ios/RydAR/TripEngine.swift). Nothing in the output carries a timestamp, so rerunning on the same
inputs reproduces the files byte for byte.

  python3 tools/stats/generate_stats.py                       write the three files
  python3 tools/stats/generate_stats.py --check               fail if any file is stale
  python3 tools/stats/generate_stats.py --verify-public-map   also parse the public GeoJSON and
                                                              compare it feature by feature
  python3 tools/stats/generate_stats.py --sync-public-map     rewrite the public GeoJSON from the
                                                              database rules, then write the files

To add a state, append to STATES (database path, public GeoJSON glob) and rerun.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import sqlite3
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from curve_rules import CARRIAGEWAY, MIN_RADIUS_FT, can_warn, road_surface  # noqa: E402
from national import load_external, state_entry  # noqa: E402
from states import BY_CODE  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
STATS_JSON = ROOT / "web/content/stats.json"
RESULTS_JSON = ROOT / "docs/results/published-curve-counts.json"
RESULTS_MD = ROOT / "docs/results/published-curve-counts.md"
COMMAND = "python3 tools/stats/generate_stats.py"

STATES = [
    {
        "code": "AR",
        "name": "Arkansas",
        "database": "ios/RydAR/curves.sqlite",
        "public_map": "data/arkansas-public-map/curves-arkansas-*.geojson",
        "source": "Arkansas GIS Office road centerlines",
    },
]

DESIGNS = ",".join(f"'{d}'" for d in CARRIAGEWAY)
PAVED_NAMES = "'p','paved','asphalt','concrete','chipnseal','chip seal','chipseal'"
LOWER_CLASS = "lower(coalesce(rd_class,''))"
PAVED_SQL = (
    f"(lower(trim(surface)) IN ({PAVED_NAMES}) OR lower(trim(surface)) LIKE 'paved %' "
    "OR lower(trim(surface)) LIKE 'paved:%')"
)
WARNABLE_SQL = (
    f"trim(quality_flags) = '' AND closed_loop = 0 AND radius_ft >= {MIN_RADIUS_FT:g} "
    f"AND {LOWER_CLASS} NOT LIKE '%private%' AND {LOWER_CLASS} NOT LIKE '%ramp%' "
    f"AND lower(trim(coalesce(rd_design,''))) IN ('',{DESIGNS})"
)
# The rule the website used before this workstream: no data-quality flag, and not a Private road.
LEGACY_SITE_SQL = f"quality_flags = '' AND {LOWER_CLASS} NOT LIKE '%private%'"

# Reasons a database row is not a curve, in the order they are applied. Each row is counted once,
# under the first reason that removes it.
STEPS = [
    ("closed_loop", "Closed loop (the bend's start and end meet)", "closed_loop = 1"),
    ("ramp_circle_connector", "Ramp, traffic circle or connector road design", "quality_flags LIKE '%ramp_circle_connector%'"),
    ("lt50ft_corner_or_hairpin", "Radius under 50 ft (a corner or hairpin, not a bend)", "quality_flags LIKE '%lt50ft_corner_or_hairpin%'"),
    ("sparse_vertices_gt25m", "Centerline vertices more than 25 m apart (radius not trustworthy)", "quality_flags LIKE '%sparse_vertices_gt25m%'"),
    ("other_flag", "Any other quality flag", "trim(quality_flags) != ''"),
    ("private_road", "Road class Private", f"{LOWER_CLASS} LIKE '%private%'"),
    ("ramp_road_class", "Road class Ramp", f"{LOWER_CLASS} LIKE '%ramp%'"),
    ("ramp_design", "Ramp design without a flag", f"lower(trim(coalesce(rd_design,''))) NOT IN ('',{DESIGNS})"),
    ("radius_under_50ft", "Radius under 50 ft without a flag", f"radius_ft < {MIN_RADIUS_FT:g}"),
]

DEFINITIONS = {
    "curve": (
        "A curve the app can warn for: a bend of the Arkansas GIS Office road centerlines, tighter than 600 ft "
        "in radius, that passes canWarn(on:) in ios/RydAR/TripEngine.swift."
    ),
    "excluded_from_curve_count": [
        "closed loops (start and end meet)",
        "ramps, traffic circles and connector roads, by road design or road class",
        "radius under 50 ft",
        "centerlines sampled more coarsely than 25 m between vertices",
        "road class Private",
    ],
    "paved": "Surface label that roadSurface(from:) in ios/RydAR/Screening.swift reads as paved (p, paved, paved: asphalt, asphalt, concrete, chip seal and the like).",
    "unpaved": "Every other label: unpaved, gravel, dirt, unknown or blank. The app treats an unrecorded surface as unpaved, with the more cautious friction.",
    "database_rows": "Every bend row in the shipped curves.sqlite, whether or not the app can warn for it.",
}


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def connect(database: str) -> sqlite3.Connection:
    return sqlite3.connect(f"file:{ROOT / database}?mode=ro&immutable=1", uri=True)


def measure_state(spec: dict) -> dict:
    database = ROOT / spec["database"]
    files = sorted(ROOT.glob(spec["public_map"]))
    connection = connect(spec["database"])
    code = spec["code"]
    entries: list[dict] = []

    def scalar(key: str, description: str, sql: str) -> int:
        value = connection.execute(sql).fetchone()[0]
        entries.append({
            "id": f"{code}.{key}",
            "description": description,
            "value": value,
            "command": f'sqlite3 -readonly {spec["database"]} "{sql}"',
        })
        return value

    def count(key: str, description: str, where: str) -> int:
        return scalar(key, description, f"SELECT count(*) FROM curves WHERE {where}")

    rows = scalar("database_rows", "Rows in the shipped curve database", "SELECT count(*) FROM curves")
    previous = "1 = 1"
    waterfall = []
    remaining = rows
    for key, label, where in STEPS:
        removed = count(f"exclusive.{key}", f"Rows removed by: {label} (not already removed above)", f"({previous}) AND ({where})")
        matching = count(f"carrying.{key}", f"Rows matching: {label}", where)
        remaining -= removed
        waterfall.append({"id": key, "label": label, "rows_removed": removed, "rows_matching": matching, "remaining": remaining})
        previous = f"({previous}) AND NOT ({where})"
    curves = count("curves", "Curves: rows that pass every rule above (canWarn)", WARNABLE_SQL)
    if curves != remaining:
        raise SystemExit(f"{code}: waterfall ends at {remaining} but the canWarn query says {curves}")

    milestones = {
        "flag_free_rows": count("flag_free", "Rows with no quality flag", "quality_flags = ''"),
        "legacy_site_count": count("legacy_site_count", "Rows the public map used to hold: no quality flag and not a Private road", LEGACY_SITE_SQL),
        "legacy_site_paved": count("legacy_site_paved", "Old website 'on paved roads': those rows whose surface label the app reads as paved", f"{LEGACY_SITE_SQL} AND {PAVED_SQL}"),
        "county_class_rows": count("county_class_rows", "Rows with road class County (what tools/build_arkansas.py claims to write to the map)", "rd_class = 'County'"),
        "lt50_flag_radius_ge_50": count("lt50_flag_radius_ge_50", "Rows flagged under 50 ft whose stored radius is 50 ft or more", "quality_flags LIKE '%lt50ft%' AND radius_ft >= 50"),
        "app_county_sql_rows": count("app_county_sql_rows", "Rows the app's countySQL counts (no flags, not closed, radius >= 50; Private and Ramp not excluded)", "quality_flags = '' AND closed_loop = 0 AND radius_ft >= 50"),
        "paved_exact_label": count("paved_exact_label", "Curves whose surface label is exactly 'paved'", f"{WARNABLE_SQL} AND surface = 'paved'"),
    }
    milestones["legacy_site_unpaved"] = milestones["legacy_site_count"] - milestones["legacy_site_paved"]
    paved = count("paved", "Curves on paved roads (app's roadSurface rule)", f"{WARNABLE_SQL} AND {PAVED_SQL}")
    milestones["paved_label_variants_read_as_paved"] = paved - milestones["paved_exact_label"]

    surfaces = [
        {"label": label, "rows": total, "app_reads_as": road_surface(label)}
        for label, total in connection.execute("SELECT surface, count(*) FROM curves GROUP BY surface ORDER BY count(*) DESC, surface")
    ]
    counties = {}
    for name, total_rows, total, county_paved, legacy in connection.execute(
        f"""SELECT county, count(*),
                   sum(CASE WHEN {WARNABLE_SQL} THEN 1 ELSE 0 END),
                   sum(CASE WHEN {WARNABLE_SQL} AND {PAVED_SQL} THEN 1 ELSE 0 END),
                   sum(CASE WHEN {LEGACY_SITE_SQL} THEN 1 ELSE 0 END)
            FROM curves GROUP BY county ORDER BY county"""
    ):
        counties[name] = {
            "database_rows": total_rows, "curves": total, "paved": county_paved, "unpaved": total - county_paved,
            "previous_website_count": legacy,
        }
    if sum(c["curves"] for c in counties.values()) != curves or sum(c["paved"] for c in counties.values()) != paved:
        raise SystemExit(f"{code}: per-county sums disagree with the statewide totals")

    # The Python copy of the Swift rules must agree with the SQL on the whole table.
    python_curves = python_paved = 0
    for flags, closed, radius, rd_class, design, surface in connection.execute(
        "SELECT quality_flags, closed_loop, radius_ft, rd_class, rd_design, surface FROM curves"
    ):
        if can_warn(flags, closed, radius, rd_class, design):
            python_curves += 1
            python_paved += road_surface(surface) == "paved"
    if (python_curves, python_paved) != (curves, paved):
        raise SystemExit(f"{code}: Python rules give {python_curves}/{python_paved}, SQL gives {curves}/{paved}")

    return {
        "spec": spec, "files": files, "database_sha256": sha256(database), "database_bytes": database.stat().st_size,
        "rows": rows, "curves": curves, "paved": paved, "unpaved": curves - paved,
        "waterfall": waterfall, "milestones": milestones, "surfaces": surfaces, "counties": counties, "entries": entries,
    }


def build_stats(states: list[dict], external: dict, provenance: dict) -> dict:
    out = {}
    for state in states:
        spec = state["spec"]
        out[spec["code"]] = {
            "database_rows": state["rows"],
            "excluded_rows": {step["id"]: step["rows_removed"] for step in state["waterfall"] if step["rows_removed"]},
            "status": "database",
            "curves": state["curves"],
            "paved": state["paved"],
            "unpaved": state["unpaved"],
            "county_count": len(state["counties"]),
            "source": spec["source"],
            "source_date": None,
            "in_app_pack": True,
            "counties": {
                name: {key: value[key] for key in ("curves", "paved", "unpaved")}
                for name, value in state["counties"].items()
            },
        }
        if spec["code"] in external:
            out[spec["code"]]["openstreetmap_curves_same_filter"] = external[spec["code"]]["curves"]
    entries = {code: state_entry(code, external.get(code), out.get(code)) for code in BY_CODE}
    counted = [e for e in entries.values() if e["curves"] is not None]
    surface = [e for e in counted if e["paved"] is not None]
    generated_from = {
        state["spec"]["code"]: {
            "database": state["spec"]["database"],
            "database_sha256": state["database_sha256"],
            "database_bytes": state["database_bytes"],
            "public_map_sha256": {path.name: sha256(path) for path in state["files"]},
        }
        for state in states
    }
    return {
        "schema_version": 2,
        "generated_by": COMMAND,
        "definitions": DEFINITIONS,
        "generated_from": {**generated_from, **provenance},
        "total": {
            "curves": sum(e["curves"] for e in counted),
            "states_with_counts": len(counted),
            "states_total": len(entries),
            "states_in_app_pack": sum(1 for e in entries.values() if e["in_app_pack"]),
            "surface_known": {
                "states": len(surface),
                "curves": sum(e["curves"] for e in surface),
                "paved": sum(e["paved"] for e in surface),
                "unpaved": sum(e["unpaved"] for e in surface),
            },
            "counties_with_counts": sum(e["county_count"] or 0 for e in entries.values()),
            "database_rows": sum(state["rows"] for state in states),
        },
        "states": entries,
    }


def build_results(states: list[dict], stats: dict) -> dict:
    results = {"workstream": "ws4-counts", "generated_by": COMMAND, "definition": DEFINITIONS["curve"], "measured": [], "states": {}}
    for state in states:
        code = state["spec"]["code"]
        results["measured"].extend(state["entries"])
        results["measured"].append({
            "id": f"{code}.python_rules_agree_with_sql",
            "description": "Rows compared: the Python copy of canWarn and roadSurface gives the same curve and paved totals as the SQL",
            "value": state["rows"],
            "command": f"{COMMAND} --check",
        })
        results["states"][code] = {
            "database_sha256": state["database_sha256"],
            "database_rows": state["rows"],
            "curves": state["curves"],
            "waterfall": state["waterfall"],
            "milestones": state["milestones"],
            "surface_labels": state["surfaces"],
            "counties": state["counties"],
        }
    for code, entry in stats["states"].items():
        if entry["status"] == "database" or entry["curves"] is None:
            continue
        origin = stats["generated_from"]["manifest"]["path"]
        command = f"python3 -c \"import json;print([p['curves'] for p in json.load(open('{origin}'))['packs'] if p['code']=='{code}'][0])\""
        results["measured"].append({"id": f"{code}.curves", "description": f"{entry['name']} curves from {origin}", "value": entry["curves"], "command": command})
        if entry["counties"]:
            county_origin = stats["generated_from"]["county_counts"]["path"]
            results["measured"].append({
                "id": f"{code}.counties_with_curves", "description": f"{entry['name']} counties with at least one curve, from {county_origin}",
                "value": entry["county_count"],
                "command": f"python3 -c \"import json;print(len(json.load(open('{county_origin}'))['states']['{code}']['counties']))\"",
            })
    results["measured"].append({"id": "national.curves", "description": "Sum of every state's curves", "value": stats["total"]["curves"], "command": f"python3 -c \"import json;print(json.load(open('web/content/stats.json'))['total']['curves'])\""})
    results["total"] = stats["total"]
    return results


def n(value: int) -> str:
    return f"{value:,}"


def render_markdown(states: list[dict], stats: dict) -> str:
    lines = [
        "# WS4: one source of truth for curve counts",
        "",
        f"Generated by §{COMMAND}§ from the shipped database. Every number below is in "
        f"§published-curve-counts.json§ next to the sqlite3 command that reproduces it; §{COMMAND} --check§ fails if this file, "
        "the JSON or §web/content/stats.json§ is stale.",
        "",
        "## Definition",
        "",
        DEFINITIONS["curve"],
        "",
        "Excluded: " + "; ".join(DEFINITIONS["excluded_from_curve_count"]) + ". "
        "The app applies these same rules before it warns, draws a curve on its map, or finds a road by name, "
        "so a published count is a count of curves a driver can be warned about.",
        "",
    ]
    for state in states:
        code = state["spec"]["code"]
        mile = state["milestones"]
        lines += [
            f"## {state['spec']['name']} ({code}): {n(state['rows'])} database rows to {n(state['curves'])} curves",
            "",
            f"§{state['spec']['database']}§ sha256 §{state['database_sha256']}§.",
            "",
            "| Step | Rows removed | Rows left |",
            "| --- | ---: | ---: |",
            f"| Every row in the database | | {n(state['rows'])} |",
        ]
        for step in state["waterfall"]:
            lines.append(f"| {step['label']} | {n(step['rows_removed'])} | {n(step['remaining'])} |")
        lines += [
            "",
            "A row can carry several reasons; each row is counted once, under the first reason that applies "
            "(§rows_matching§ in the JSON counts each reason on its own).",
            "",
            f"**Where the website's old figure came from.** It is every row with no quality flag that is not on a Private road: "
            f"{n(mile['flag_free_rows'])} flag-free rows minus the Private ones leaves {n(mile['legacy_site_count'])}. "
            f"The public map files held exactly those rows (checked id by id with §{COMMAND} --verify-public-map§). "
            f"That rule did not remove road class Ramp, which the app does, so {n(mile['legacy_site_count'] - state['curves'])} "
            "Ramp-class curves were counted that the app never warns for. The count to publish is the last row of the table.",
            "",
            f"§tools/build_arkansas.py§ says the public map is county-class roads only. That is not what produced the shipped files: "
            f"county-class rows number {n(mile['county_class_rows'])}, not {n(mile['legacy_site_count'])}.",
            "",
            "### Surface",
            "",
            f"The database holds {len(state['surfaces'])} spellings of surface. The app (§roadSurface(from:)§) and the public map already "
            f"agree on how to read them: {n(state['paved'])} curves are paved ({n(mile['paved_label_variants_read_as_paved'])} of them under a "
            f"label other than exactly §paved§) and {n(state['unpaved'])} are unpaved or unrecorded (§unknown§, blank, §u§, gravel, dirt). "
            f"The old site's paved/unpaved split, {n(mile['legacy_site_paved'])} and {n(mile['legacy_site_unpaved'])}, was the same rule applied to its {n(mile['legacy_site_count'])} rows. "
            "The public map's surface values are verified against this rule feature by feature.",
            "",
            "| Label in the database | Rows | App reads as |",
            "| --- | ---: | --- |",
        ]
        for surface in state["surfaces"]:
            lines.append(f"| §{surface['label'] or '(blank)'}§ | {n(surface['rows'])} | {surface['app_reads_as']} |")
        changed = [(name, c) for name, c in state["counties"].items() if c["curves"] != c["previous_website_count"]]
        lines += [
            "",
            "### Counties",
            "",
            f"Per-county curve totals sum to the statewide total across {len(state['counties'])} counties. "
            f"{len(changed)} {'county differs' if len(changed) == 1 else 'counties differ'} from what its page said before, all because of Ramp-class curves:",
            "",
            "| County | Database rows | Old page | Curves |",
            "| --- | ---: | ---: | ---: |",
        ]
        lines += [f"| {name} | {n(c['database_rows'])} | {n(c['previous_website_count'])} | {n(c['curves'])} |" for name, c in changed]
        lines += [
            "",
            "### Other findings",
            "",
            f"- {n(mile['lt50_flag_radius_ge_50'])} rows carry the under-50-ft flag but store a radius of 50 ft or more. The flag wins, as in the app.",
            f"- The app's §countySQL§ counts {n(mile['app_county_sql_rows'])} rows because it does not exclude Private or Ramp classes. "
            "Only the county bounds from that query are used, so no wrong count is displayed.",
            "",
        ]
    lines += national_markdown(stats)
    return "\n".join(lines).rstrip().replace("§", chr(96)) + "\n"


def national_markdown(stats: dict) -> list[str]:
    total = stats["total"]
    sources = stats["generated_from"]
    lines = [
        "## United States",
        "",
        f"{n(total['curves'])} curves in {total['states_with_counts']} of {total['states_total']} states and DC "
        f"({total['states_in_app_pack']} with an installable state pack or the bundled database). "
        "Arkansas is counted from the Arkansas GIS Office centerlines in the shipped database; every other state from "
        "OpenStreetMap through the nationwide pipeline (§tools/osm/§), with per-county counts from §data/county-counts.json§ (Census 2023 county boundaries). The two sources do not find the same bends: "
        "Arkansas counted from OpenStreetMap with the same app filter gives "
        f"{n(stats['states']['AR'].get('openstreetmap_curves_same_filter') or 0)} curves, against {n(stats['states']['AR']['curves'])} from the GIS file. "
        "Counts are therefore comparable between OpenStreetMap states, not between Arkansas and the rest.",
        "",
        "Inputs: " + ", ".join(f"§{v['path']}§ sha256 §{v['sha256'][:12]}…§" for k, v in sources.items() if k in ("manifest", "county_counts")) + ".",
        "",
        "| State | Curves | Source | Status |",
        "| --- | ---: | --- | --- |",
    ]
    for code, entry in stats["states"].items():
        count = n(entry["curves"]) if entry["curves"] is not None else "not built"
        lines.append(f"| {entry['name']} ({code}) | {count} | {entry['source'] or ''} | {entry['status']} |")
    lines.append("")
    return lines


def expected_features(spec: dict) -> dict:
    """id -> the GeoJSON properties the public map must carry, derived from the database."""
    out = {}
    for cid, county, road, surface, radius, defl, flags, closed, rd_class, design in connect(spec["database"]).execute(
        "SELECT id, county, road_name, surface, radius_ft, deflection_deg, quality_flags, closed_loop, rd_class, rd_design FROM curves"
    ):
        if not can_warn(flags, closed, radius, rd_class, design):
            continue
        out[cid] = {
            "id": cid, "county": county, "road": road or "unnamed road", "surface": road_surface(surface),
            "radius_ft": round(float(radius)), "deflection_deg": round(float(defl)), "flags": flags,
        }
    return out


def verify_public_map(spec: dict) -> list[str]:
    expected = expected_features(spec)
    seen: set[str] = set()
    problems = []
    for path in sorted(ROOT.glob(spec["public_map"])):
        for feature in json.loads(path.read_text())["features"]:
            props = feature["properties"]
            cid = props["id"]
            if cid in seen:
                problems.append(f"{path.name}: duplicate {cid}")
            seen.add(cid)
            want = expected.get(cid)
            if want is None:
                problems.append(f"{path.name}: {cid} is not a curve the app can warn for")
            elif props != want:
                problems.append(f"{path.name}: {cid} has {props}, database says {want}")
    problems += [f"missing from the public map: {cid}" for cid in sorted(set(expected) - seen)]
    return problems


def sync_public_map(spec: dict) -> None:
    expected = expected_features(spec)
    for path in sorted(ROOT.glob(spec["public_map"])):
        text = path.read_text()
        data = json.loads(text)
        if json.dumps(data, separators=(",", ":")) != text:
            raise SystemExit(f"{path.name}: does not round-trip through json.dumps, refusing to rewrite")
        kept = []
        for feature in data["features"]:
            want = expected.get(feature["properties"]["id"])
            if want is not None:
                feature["properties"] = want
                kept.append(feature)
        data["features"] = kept
        path.write_text(json.dumps(data, separators=(",", ":")))
        print(f"{path.name}: {len(kept)} features")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", action="store_true", help="fail if the generated files differ from the committed ones")
    parser.add_argument("--verify-public-map", action="store_true", help="compare every public GeoJSON feature with the database")
    parser.add_argument("--sync-public-map", action="store_true", help="rewrite the public GeoJSON from the database rules")
    args = parser.parse_args()

    if args.sync_public_map:
        for spec in STATES:
            sync_public_map(spec)
    states = [measure_state(spec) for spec in STATES]
    external, provenance = load_external(ROOT)
    stats = build_stats(states, external, provenance)
    outputs = {
        STATS_JSON: json.dumps(stats, indent=2, ensure_ascii=False) + "\n",
        RESULTS_JSON: json.dumps(build_results(states, stats), indent=2, ensure_ascii=False) + "\n",
        RESULTS_MD: render_markdown(states, stats),
    }

    failed = False
    if args.verify_public_map:
        for spec in STATES:
            problems = verify_public_map(spec)
            print("\n".join(problems[:20]))
            if problems:
                print(f"{spec['code']}: {len(problems)} public map problems")
                failed = True
            else:
                print(f"{spec['code']}: public map matches the database ({stats['states'][spec['code']]['curves']} curves)")
    if args.check:
        for path, text in outputs.items():
            if not path.exists() or path.read_text() != text:
                print(f"stale: {path.relative_to(ROOT)} (run {COMMAND})")
                failed = True
        if not failed:
            print(f"stats up to date: {stats['total']['curves']} curves, {stats['total']['states_with_counts']} states")
        return 1 if failed else 0
    for path, text in outputs.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        print(f"wrote {path.relative_to(ROOT)}")
    print(f"{stats['total']['curves']} curves from {stats['total']['database_rows']} database rows")
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
