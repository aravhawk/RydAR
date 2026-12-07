#!/usr/bin/env python3
"""Turn per-state record files into distributable packs.

  python3 tools/osm/make_packs.py                 # every state with a records file, RYDC format
  python3 tools/osm/make_packs.py AR TX --force
  python3 tools/osm/make_packs.py --format sqlite # app-schema sqlite fallback (same rows the app queries)

Default format is RYDC v1 (tools/compact/rydc.py, settled by workstream 1): `rydc.build_pack` drops
curves the app cannot warn from (its port of `canWarn`), fits arcs to the polyline within 0.5 m, and
writes one mmap-able file. Curve ids become `<county FIPS>-<UTM zone>-<index>`, the
`<group>-<int>-<int>` shape RYDC requires, unique within a state. Output goes to WORK/packs/<ST>.rydc plus
<ST>.pack.json (curve count, bytes, sha256, build stats).
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sqlite3
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import download  # noqa: E402
import states  # noqa: E402

WORK = Path(os.environ.get("RYDAR_PACK_WORK", download.WORK))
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


def rydc_records(records: Path):
    """Records in the RYDC schema (tools/compact/README.md), one per curve, joined with curve_extra for the county FIPS."""
    connection = sqlite3.connect(f"file:{records}?mode=ro", uri=True)
    query = (
        "SELECT c.id, c.county, c.road_name, c.surface, c.radius_ft, c.deflection_deg, c.rd_class, c.rd_design, "
        "c.closed_loop, c.quality_flags, c.lat, c.lon, c.coordinates_json, e.county_fips "
        "FROM curves c JOIN curve_extra e ON e.id = c.id ORDER BY c.rowid"
    )
    for cid, county, road, surface, radius, defl, cls, design, closed, flags, lat, lon, coords, fips in connection.execute(query):
        _, zone, _, index = cid.split("-")
        yield {"id": f"{fips}-{zone}-{index}", "county": county, "road_name": road or "", "surface": surface or "",
               "radius_ft": radius, "deflection_deg": defl, "rd_class": cls, "rd_design": design, "closed_loop": closed,
               "quality_flags": flags, "lat": lat, "lon": lon, "coordinates": json.loads(coords)}


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        while chunk := handle.read(1 << 22):
            digest.update(chunk)
    return digest.hexdigest()


def pack_one(code: str, fmt: str, workers: int, force: bool, deadline: float | None) -> str | None:
    records = WORK / "records" / f"{code}.sqlite"
    stats_path = WORK / "records" / f"{code}.stats.json"
    if not records.exists() or not stats_path.exists():
        return None
    out = WORK / "packs" / fmt
    out.mkdir(parents=True, exist_ok=True)
    dest = out / f"{code}.{fmt}"
    meta = out / f"{code}.pack.json"
    stats = json.loads(stats_path.read_text())
    if meta.exists() and not force and json.loads(meta.read_text()).get("extract_sha256") == stats.get("extract_sha256"):
        return None
    if deadline is not None and time.time() > deadline:
        return f"{code} skipped (time budget)"
    started = time.time()
    build = None
    if fmt == "sqlite":
        count = write_pack(records, dest)
    else:
        sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "compact"))
        import rydc

        build = rydc.build_pack(rydc_records(records), str(dest), tol_m=0.5, workers=workers)
        count = build["records_kept"]
    meta.write_text(json.dumps({
        "code": code, "format": fmt, "curves": count, "build_stats": build,
        "bytes": dest.stat().st_size, "sha256": sha256_file(dest),
        "extract_sha256": stats.get("extract_sha256"), "extract_last_modified": stats.get("extract_last_modified"),
        "records_curves": stats.get("curves"), "pack_seconds": round(time.time() - started, 1),
    }, indent=1))
    return f"{code} {count} {dest.stat().st_size}"


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("states", nargs="*")
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--format", choices=("rydc", "sqlite"), default="rydc")
    parser.add_argument("--jobs", type=int, default=4, help="states packed in parallel, one process each")
    parser.add_argument("--workers", type=int, default=1, help="processes inside one state's fit (use with --jobs 1 for a very large state)")
    parser.add_argument("--max-minutes", type=float, help="start no new state after this many minutes (rerun to continue)")
    args = parser.parse_args()
    codes = [c.upper() for c in args.states] or list(states.STATES)
    done = {c: json.loads((WORK / "records" / f"{c}.stats.json").read_text())["curves_clean"] for c in codes if (WORK / "records" / f"{c}.stats.json").exists()}
    codes = sorted(done, key=done.get)
    deadline = time.time() + args.max_minutes * 60 if args.max_minutes else None
    from concurrent.futures import ProcessPoolExecutor

    if args.jobs == 1:
        for code in codes:
            message = pack_one(code, args.format, args.workers, args.force, deadline)
            if message:
                print(message, flush=True)
        return
    with ProcessPoolExecutor(args.jobs) as pool:
        futures = [pool.submit(pack_one, c, args.format, args.workers, args.force, deadline) for c in codes]
        for future in futures:
            message = future.result()
            if message:
                print(message, flush=True)


if __name__ == "__main__":
    main()
