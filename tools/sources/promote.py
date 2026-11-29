"""Choose, per sparse-geometry state, between the authoritative-only build and the OSM-geometry hybrid.

    python3 tools/sources/promote.py [--dry-run] SD ME IN NM WI NE

For every state that has both records/<ST>.sqlite (authoritative or HPMS geometry) and records/<ST>-osm.sqlite (OSM
geometry with the authoritative or HPMS surface laid over it, config "<ST>@osm"), the hybrid replaces the state's build
when the authoritative-only build yields fewer than HYBRID_RATIO of the hybrid's app-eligible curves (its road coverage or
vertex density is the limit). The authoritative-only files are kept as <ST>-auth.*. The decision and both builds' numbers
are written into data/sources/results/<ST>.json under "variant_decision"; validation stays that of the authoritative-only
build because a hybrid's geometry is OSM's own, so a recall against OSM would be circular.
"""

from __future__ import annotations

import argparse
import json
import sqlite3
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import hpms  # noqa: E402

W10 = hpms.WORK
RESULTS = HERE.parents[1] / "data" / "sources" / "results"
HYBRID_RATIO = 0.75


def flags_of(sqlite_path: Path) -> dict:
    connection = sqlite3.connect(f"file:{sqlite_path}?mode=ro", uri=True)
    total, closed, sparse, small, ramp, private, known = connection.execute(
        "SELECT COUNT(*), SUM(closed_loop), SUM(quality_flags LIKE '%sparse%'), SUM(quality_flags LIKE '%lt50%'), SUM(quality_flags LIKE '%ramp%'), "
        "SUM(LOWER(COALESCE(rd_class, '')) LIKE '%private%'), SUM(LOWER(COALESCE(surface, 'unknown')) NOT IN ('unknown', '')) FROM curves").fetchone()
    connection.close()
    return {"curves": total, "closed_loop": closed, "sparse_vertices": sparse, "lt50ft": small, "ramp_like": ramp, "private_class": private,
            "surface_known_share_pct": round(100 * known / max(total, 1), 2)}


def brief(stats: dict, flags: dict) -> dict:
    keys = ("primary", "ways", "way_km", "vertices_per_km", "curves", "curves_clean", "surface_pct_km_final", "redistribution")
    return {**{key: stats.get(key) for key in keys}, "flags": flags}


def promote(code: str, dry_run: bool) -> dict:
    records = W10 / "records"
    hybrid_stats_path = records / f"{code}-osm.stats.json"
    if not hybrid_stats_path.exists():
        return {"state": code, "chosen": "unchanged", "reason": "no pending hybrid build"}
    auth_stats = json.loads((records / f"{code}.stats.json").read_text())
    auth_sqlite, hybrid_sqlite = records / f"{code}.sqlite", records / f"{code}-osm.sqlite"
    hybrid_stats = json.loads(hybrid_stats_path.read_text())
    auth_flags = flags_of(auth_sqlite)
    hybrid_flags = flags_of(hybrid_sqlite)
    ratio = auth_stats["curves_clean"] / max(hybrid_stats["curves_clean"], 1)
    chosen = "osm-geometry-hybrid" if ratio < HYBRID_RATIO else "authoritative-only"
    decision = {"rule": f"hybrid when authoritative-only app-eligible curves < {HYBRID_RATIO} x hybrid's", "app_eligible_ratio": round(ratio, 3), "chosen": chosen,
                "authoritative_only": brief(auth_stats, auth_flags), "hybrid": brief(hybrid_stats, hybrid_flags)}
    if dry_run:
        return {"state": code, **decision}
    summary_path = RESULTS / f"{code}.json"
    summary = json.loads(summary_path.read_text())
    summary["variant_decision"] = decision
    if chosen == "osm-geometry-hybrid":
        for suffix in (".sqlite", ".stats.json"):
            (records / f"{code}{suffix}").rename(records / f"{code}-auth{suffix}")
            (records / f"{code}-osm{suffix}").rename(records / f"{code}{suffix}")
        hybrid_stats["variant"] = "osm-geometry-hybrid"
        (records / f"{code}.stats.json").write_text(json.dumps(hybrid_stats, indent=1))
        summary["authoritative_only"] = {"build": auth_stats, "flags": auth_flags}
        summary["build"], summary["flags"], summary["variant"] = hybrid_stats, hybrid_flags, "osm-geometry-hybrid"
        summary["pack"] = None
    summary_path.write_text(json.dumps(summary, indent=1))
    return {"state": code, **decision}


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("states", nargs="+")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    for code in args.states:
        result = promote(code.upper(), args.dry_run)
        print(json.dumps({key: result[key] for key in ("state", "chosen", "app_eligible_ratio") if key in result}))
