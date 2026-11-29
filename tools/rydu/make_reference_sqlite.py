#!/usr/bin/env python3
"""Per-state records -> the lossless reference the RYDU file is compared against.

  python3 tools/rydu/make_reference_sqlite.py OUT.sqlite records/AR.sqlite [records/TX.sqlite ...]

Writes one SQLite file in the app's schema (SQLiteCurveStore reads it as is) with every row the app queries
(quality_flags = '' AND closed_loop = 0 AND radius_ft >= 50, the filter of the WS3 sqlite packs) from all the given
records: the polyline, the radius and every other column exactly as the records hold them, and the id rewritten to the id
the RYDU and RYDC packs use, <county FIPS>-<UTM zone>-<index>. The engine's canWarn still runs on it at drive time,
exactly as for the shipped file. With every state given it is the whole US stored the old, lossless way (about 3.8 GB).
"""

import sqlite3
import sys
from pathlib import Path

COLUMNS = ("county, road_name, surface, radius_ft, deflection_deg, length_m, rd_class, rd_design, turn_dir, "
           "closed_loop, quality_flags, osm_maxspeed, lat, lon, min_lat, max_lat, min_lon, max_lon, coordinates_json")
SELECT = (
    "SELECT c.id, e.county_fips, " + ", ".join("c." + name.strip() for name in COLUMNS.split(",")) +
    " FROM curves c JOIN curve_extra e ON e.id = c.id"
    " WHERE c.quality_flags = '' AND c.closed_loop = 0 AND c.radius_ft >= 50 ORDER BY c.rowid")


def main(out: str, records: list[str]) -> None:
    target = sqlite3.connect(out)
    first = sqlite3.connect(f"file:{records[0]}?mode=ro", uri=True)
    for (sql,) in first.execute("SELECT sql FROM sqlite_master WHERE name IN ('curves','curves_bbox','curves_county_class') ORDER BY type DESC"):
        target.execute(sql)
    total = 0
    for path in records:
        source = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
        batch = []
        for row in source.execute(SELECT):
            _, zone, _, index = row[0].split("-")
            batch.append((f"{row[1]}-{zone}-{index}",) + tuple(row[2:]))
        target.executemany(f"INSERT INTO curves (id, {COLUMNS}) VALUES ({','.join('?' * 20)})", batch)
        target.commit()
        total += len(batch)
        print(Path(path).stem, len(batch), flush=True)
    target.execute("VACUUM")
    print(total, "rows ->", out)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2:])
