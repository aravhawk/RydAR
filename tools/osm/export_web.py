#!/usr/bin/env python3
"""Tile-friendly web export of the app-eligible curves, per state. Outputs are not committed.

  python3 tools/osm/export_web.py [ST ...] [--pmtiles]

Writes under ~/.capy/work/ws3/web/ :
  points/<ST>.geojsonl   one Point per curve (sharpest point): id, r (radius ft), s (p|u|?), n (road), d (deflection deg)
  lines/<ST>.geojsonl    one LineString per curve (5 decimal places, about 1 m), same properties
  index.json             per state: curves, file sizes, bbox
  with --pmtiles (needs tippecanoe 2.17+, apt install tippecanoe):
  pmtiles/<ST>.pmtiles   both layers, zoom 4..14, lines appear from zoom 9
  pmtiles/US-points.pmtiles   all states' points, zoom 0..9, for the zoomed-out national map

GeoJSONSeq (one feature per line) streams and is what tippecanoe reads. Rows are the same curves
the app can warn from: they come from the per-state records, filtered by rydc.can_warn.
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "compact"))
import download  # noqa: E402
import make_packs  # noqa: E402
import rydc  # noqa: E402
import states  # noqa: E402

OUT = download.WORK / "web"


def surface_code(label: str) -> str:
    return {"paved": "p", "unpaved": "u"}.get(label, "?")


def export_state(code: str) -> dict | None:
    records = download.WORK / "records" / f"{code}.sqlite"
    if not records.exists():
        return None
    (OUT / "points").mkdir(parents=True, exist_ok=True)
    (OUT / "lines").mkdir(parents=True, exist_ok=True)
    count = 0
    west, south, east, north = 180.0, 90.0, -180.0, -90.0
    with open(OUT / "points" / f"{code}.geojsonl", "w") as points, open(OUT / "lines" / f"{code}.geojsonl", "w") as lines:
        for record in make_packs.rydc_records(records):
            if not rydc.can_warn(record):
                continue
            props = {"id": record["id"], "r": round(record["radius_ft"]), "s": surface_code(record["surface"]),
                     "n": record["road_name"], "d": round(record["deflection_deg"] or 0)}
            coords = [[round(x, 5), round(y, 5)] for x, y in record["coordinates"]]
            points.write(json.dumps({"type": "Feature", "properties": props, "geometry": {"type": "Point", "coordinates": [round(record["lon"], 5), round(record["lat"], 5)]}}, separators=(",", ":")) + "\n")
            lines.write(json.dumps({"type": "Feature", "properties": props, "geometry": {"type": "LineString", "coordinates": coords}}, separators=(",", ":")) + "\n")
            count += 1
            for x, y in coords:
                west, east, south, north = min(west, x), max(east, x), min(south, y), max(north, y)
    return {
        "name": states.STATES[code][0], "curves": count, "bbox": [round(west, 4), round(south, 4), round(east, 4), round(north, 4)],
        "points_bytes": (OUT / "points" / f"{code}.geojsonl").stat().st_size, "lines_bytes": (OUT / "lines" / f"{code}.geojsonl").stat().st_size,
    }


def tile_state(code: str) -> int:
    (OUT / "pmtiles").mkdir(parents=True, exist_ok=True)
    target = OUT / "pmtiles" / f"{code}.pmtiles"
    subprocess.run(["tippecanoe", "-q", "-f", "-o", str(target), "-Z4", "-z14", "--drop-densest-as-needed", "--extend-zooms-if-still-dropping",
                    "-L", f"points:{OUT / 'points' / f'{code}.geojsonl'}", "-L", f"lines:{OUT / 'lines' / f'{code}.geojsonl'}"], check=True)
    return target.stat().st_size


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("states", nargs="*")
    parser.add_argument("--pmtiles", action="store_true")
    args = parser.parse_args()
    codes = [c.upper() for c in args.states] or list(states.STATES)
    index_path = OUT / "index.json"
    index = json.loads(index_path.read_text()) if index_path.exists() else {}
    for code in codes:
        entry = export_state(code)
        if entry is None:
            continue
        if args.pmtiles:
            entry["pmtiles_bytes"] = tile_state(code)
        index[code] = entry
        print(code, entry, flush=True)
        index_path.write_text(json.dumps(index, indent=1))
    if args.pmtiles and not args.states:
        inputs = [f"-L{c}:{OUT / 'points' / f'{c}.geojsonl'}" for c in index]
        target = OUT / "pmtiles" / "US-points.pmtiles"
        subprocess.run(["tippecanoe", "-q", "-f", "-o", str(target), "-Z0", "-z9", "--drop-densest-as-needed", "-l", "points",
                        *[str(OUT / "points" / f"{c}.geojsonl") for c in index]], check=True)
        index["_US_points_pmtiles_bytes"] = target.stat().st_size
        index_path.write_text(json.dumps(index, indent=1))


if __name__ == "__main__":
    main()
