#!/usr/bin/env python3
"""Per-state records (tools/osm output) -> RYDU export: one text line per curve the app can warn from.

  python3 tools/rydu/export_records.py records/AR.sqlite export/AR.tsv

The RYDU builder (tools/rydu/RydUBuild) reads these files. The export applies every app rule that is
not geometry, using the same functions the RYDC builder uses (tools/compact/rydc.py):

  canWarn            can_warn()           curves the app never warns from are dropped
  surface            road_surface_paved() one bit, same rules as roadSurface(from:)
  radius             quantize_radius()    uint16 x 0.01 ft chosen so every spoken advisory, band and label is unchanged
  deflection         rounded to the integer the map prints
  marker             _marker_code()       8-bit fraction of the path length (map pin only)
  geometry           the polyline as integers on the 1e-5 degree lattice the records already use (exact)

Line format (tab separated), after the header line "RYDU-EXPORT 1":
  fips  zone  index  chain  county  name  paved  radius_code  deflection  marker  radius_exact  x0 y0 x1 y1 ...
x is longitude and y is latitude, both in 1e-5 degrees. fips is the id prefix (county FIPS), zone and index
radius_exact is always the exact double. The builder uses it when radius_code is 0 (no 0.01 ft code keeps every spoken advisory, band
and label, about 1 curve in 50,000) and, with --exact-radius, for every curve. x, y, zone and index are integers; zone and index are the two integers of the curve id ("<fips>-<zone>-<index>"), chain groups curves of one road
(consecutive curves of a chain are stored together). A source with no chain notion writes a unique chain per curve.
"""

from __future__ import annotations

import json
import sqlite3
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "compact"))
import rydc  # noqa: E402

QUERY = (
    "SELECT c.id, c.county, c.road_name, c.surface, c.radius_ft, c.deflection_deg, c.rd_class, c.rd_design, "
    "c.closed_loop, c.quality_flags, c.lat, c.lon, c.coordinates_json, e.county_fips "
    "FROM curves c JOIN curve_extra e ON e.id = c.id ORDER BY c.rowid"
)


def lattice(coords):
    out = []
    for lon, lat in coords:
        x, y = round(lon * 1e5), round(lat * 1e5)
        if abs(x / 1e5 - lon) > 1e-9 or abs(y / 1e5 - lat) > 1e-9:
            raise ValueError(f"coordinate {lon},{lat} is not on the 1e-5 degree lattice")
        out.append((x, y))
    return out


def export(records_path: Path, out_path: Path) -> dict:
    connection = sqlite3.connect(f"file:{records_path}?mode=ro", uri=True)
    kept = dropped = radius_inexact = 0
    with open(out_path, "w", encoding="utf-8") as out:
        out.write("RYDU-EXPORT 1\n")
        for cid, county, road, surface, radius, defl, cls, design, closed, flags, lat, lon, coords_json, fips in connection.execute(QUERY):
            rec = {"radius_ft": radius, "quality_flags": flags, "closed_loop": closed, "rd_class": cls, "rd_design": design}
            if not rydc.can_warn(rec):
                dropped += 1
                continue
            _, zone, chain, index = cid.split("-")
            coords = json.loads(coords_json)
            points = lattice(coords)
            if len(points) < 2:
                raise ValueError(f"{cid}: fewer than two vertices")
            rcode, exact = rydc.quantize_radius(radius)
            radius_inexact += 0 if exact else 1
            if not exact:
                rcode = 0
            marker = rydc._marker_code(coords, (lat, lon))
            name = (road or "").replace("\\", "\\\\").replace("\t", "\\t").replace("\n", "\\n").replace("\r", "\\r")
            flat = " ".join(f"{x} {y}" for x, y in points)
            out.write("\t".join((
                fips, zone, index, chain, county or "", name,
                "1" if rydc.road_surface_paved(surface or "") else "0",
                str(rcode), str(max(0, int(round(defl or 0)))), str(marker), repr(float(radius)), flat)) + "\n")
            kept += 1
    return {"kept": kept, "dropped": dropped, "radius_signature_not_preservable": radius_inexact}


if __name__ == "__main__":
    print(json.dumps(export(Path(sys.argv[1]), Path(sys.argv[2]))))
