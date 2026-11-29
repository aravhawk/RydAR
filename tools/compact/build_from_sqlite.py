#!/usr/bin/env python3
"""Build a RYDC pack from the shipping curves.sqlite.

    python3 tools/compact/build_from_sqlite.py ios/RydAR/curves.sqlite ios/RydAR/curves.rydc [--tol 0.5] [--limit N]
"""
import argparse
import json
import os
import sqlite3
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rydc  # noqa: E402

COLS = ("id, county, road_name, surface, radius_ft, deflection_deg, rd_class, rd_design, closed_loop, "
        "quality_flags, lat, lon, coordinates_json")


def records(db_path, limit=None):
    db = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True)
    sql = f"SELECT {COLS} FROM curves ORDER BY rowid" + (f" LIMIT {int(limit)}" if limit else "")
    for (cid, county, road, surface, radius, defl, cls, design, closed, flags, lat, lon, coords) in db.execute(sql):
        yield {"id": cid, "county": county, "road_name": road or "", "surface": surface or "",
               "radius_ft": radius, "deflection_deg": defl, "rd_class": cls, "rd_design": design,
               "closed_loop": closed, "quality_flags": flags, "lat": lat, "lon": lon,
               "coordinates": json.loads(coords)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("sqlite")
    ap.add_argument("out")
    ap.add_argument("--tol", type=float, default=0.5, help="max fit deviation in meters")
    ap.add_argument("--limit", type=int)
    ap.add_argument("--workers", type=int, default=os.cpu_count() or 1)
    ap.add_argument("--keep-unwarnable", action="store_true")
    a = ap.parse_args()
    t = time.time()
    stats = rydc.build_pack(records(a.sqlite, a.limit), a.out, tol_m=a.tol, workers=a.workers,
                            keep_unwarnable=a.keep_unwarnable)
    stats["build_seconds"] = round(time.time() - t, 1)
    print(json.dumps(stats, indent=2))


if __name__ == "__main__":
    main()
