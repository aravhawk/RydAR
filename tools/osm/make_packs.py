#!/usr/bin/env python3
"""Turn per-state record files into distributable packs.

  python3 tools/osm/make_packs.py                 # every state with a records file
  python3 tools/osm/make_packs.py AR TX --force

Pack format: PROVISIONAL "sqlite" format, the same schema as ios/RydAR/curves.sqlite restricted to
the rows the app actually warns from (quality_flags = '' AND closed_loop = 0 AND radius_ft >= 50;
the same predicate as SQLiteCurveStore). Workstream 1's compact on-device format
(tools/compact/) replaces this writer once its README marks the format settled: add a
`compact` branch in write_pack() and rerun this one command; the manifest step reads whatever
this step wrote. Output goes to WORK/packs/<ST>.pack plus <ST>.pack.json (curve count, sha256).
"""

from __future__ import annotations

import argparse
import hashlib
import json
import sqlite3
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import download  # noqa: E402
import states  # noqa: E402

WORK = download.WORK
ELIGIBLE = "quality_flags = '' AND closed_loop = 0 AND radius_ft >= 50"
COLUMNS = ("id, county, road_name, surface, radius_ft, deflection_deg, length_m, rd_class, rd_design, turn_dir, "
           "closed_loop, quality_flags, osm_maxspeed, lat, lon, min_lat, max_lat, min_lon, max_lon, coordinates_json")


def write_pack(records: Path, dest: Path) -> int:
    """Writes the sqlite-format pack, returns the curve count."""
    if dest.exists():
        dest.unlink()
    connection = sqlite3.connect(dest)
    schema = sqlite3.connect(records).execute("SELECT sql FROM sqlite_master WHERE name IN ('curves','curves_bbox','curves_county_class') ORDER BY type DESC").fetchall()
    for (sql,) in schema:
        connection.execute(sql)
    connection.execute("ATTACH DATABASE ? AS src", (str(records),))
    connection.execute(f"INSERT INTO main.curves ({COLUMNS}) SELECT {COLUMNS} FROM src.curves WHERE {ELIGIBLE}")
    connection.commit()
    count = connection.execute("SELECT COUNT(*) FROM main.curves").fetchone()[0]
    connection.execute("DETACH DATABASE src")
    connection.execute("PRAGMA journal_mode = DELETE")
    connection.execute("VACUUM")
    connection.close()
    return count


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        while chunk := handle.read(1 << 22):
            digest.update(chunk)
    return digest.hexdigest()


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("states", nargs="*")
    parser.add_argument("--force", action="store_true")
    args = parser.parse_args()
    codes = [c.upper() for c in args.states] or list(states.STATES)
    out = WORK / "packs"
    out.mkdir(parents=True, exist_ok=True)
    for code in codes:
        records = WORK / "records" / f"{code}.sqlite"
        if not records.exists():
            continue
        dest = out / f"{code}.pack"
        meta = out / f"{code}.pack.json"
        stats = json.loads((WORK / "records" / f"{code}.stats.json").read_text())
        if meta.exists() and not args.force and json.loads(meta.read_text()).get("extract_sha256") == stats.get("extract_sha256"):
            continue
        started = time.time()
        count = write_pack(records, dest)
        meta.write_text(json.dumps({
            "code": code, "format": "sqlite", "curves": count, "bytes": dest.stat().st_size, "sha256": sha256_file(dest),
            "extract_sha256": stats.get("extract_sha256"), "extract_last_modified": stats.get("extract_last_modified"),
            "records_curves": stats.get("curves"), "pack_seconds": round(time.time() - started, 1),
        }, indent=1))
        print(code, count, dest.stat().st_size, flush=True)


if __name__ == "__main__":
    main()
