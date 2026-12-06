#!/usr/bin/env python3
"""Write data/state-manifest.json from the packs in WORK/packs and the Census state outlines.

  python3 tools/osm/make_manifest.py [--out data/state-manifest.json]

The manifest is what the app downloads (ios/RydAR/StatePacks.swift: StatePackManifest) and what
the website can read for per-state counts. `url` is relative to the manifest's own URL (tools/osm/stage_upload.py lays the files out that way); no
download host exists yet. Outlines are Census 2023 cartographic state boundaries simplified to 0.005 degrees
(about 500 m), exterior rings only, flat [lon, lat, ...].
"""

from __future__ import annotations

import argparse
import email.utils
import json
import os
import sys
import time
from pathlib import Path

import geopandas as gpd

sys.path.insert(0, str(Path(__file__).resolve().parent))
import download  # noqa: E402
import states  # noqa: E402

REPO = Path(__file__).resolve().parents[2]
PACK_WORK = Path(os.environ.get("RYDAR_PACK_WORK", download.WORK))
TOLERANCE_DEG = 0.005
MIN_RING_AREA_DEG2 = 1e-4


def outlines() -> dict[str, list[list[float]]]:
    folder = download.download_boundaries()
    frame = gpd.read_file(f"zip://{folder / 'cb_2023_us_state_500k.zip'}").to_crs(4326)
    result = {}
    for _, row in frame.iterrows():
        code = row["STUSPS"]
        if code not in states.STATES:
            continue
        polygons = list(row.geometry.simplify(TOLERANCE_DEG).geoms) if row.geometry.geom_type == "MultiPolygon" else [row.geometry.simplify(TOLERANCE_DEG)]
        rings = []
        for polygon in polygons:
            if polygon.is_empty or polygon.area < MIN_RING_AREA_DEG2:
                continue
            rings.append([round(v, 3) for x, y in polygon.exterior.coords for v in (x, y)])
        result[code] = rings
    return result


def iso_date(http_date: str | None) -> str | None:
    if not http_date:
        return None
    return time.strftime("%Y-%m-%d", email.utils.parsedate(http_date))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", type=Path, default=REPO / "data" / "state-manifest.json")
    parser.add_argument("--format", default="rydc")
    args = parser.parse_args()
    shapes = outlines()
    packs = []
    for code in states.STATES:
        meta_path = PACK_WORK / "packs" / args.format / f"{code}.pack.json"
        if not meta_path.exists():
            continue
        meta = json.loads(meta_path.read_text())
        stats_path = PACK_WORK / "records" / f"{code}.stats.json"
        stats = json.loads(stats_path.read_text()) if stats_path.exists() else {}
        sources = stats.get("sources") or [{"name": "OpenStreetMap via Geofabrik", "license": "ODbL 1.0, attribution required", "license_class": "odbl", "role": "geometry"}]
        packs.append({
            "code": code, "name": states.STATES[code][0], "curves": meta["curves"], "bytes": meta["bytes"],
            "sha256": meta["sha256"], "url": f"packs/{code}-{meta['sha256'][:12]}.{meta['format']}", "format": meta["format"],
            "source_extract_date": iso_date(meta.get("extract_last_modified")),
            "source": " + ".join(dict.fromkeys(s["name"] for s in sources)),
            "sources": sources,
            "redistribution": stats.get("redistribution", "allowed"),
            "outline": shapes[code],
        })
    manifest = {
        "version": 1,
        "generated": time.strftime("%Y-%m-%d", time.gmtime()),
        "curve_definition": "radius under 600 ft at the sharpest point, no quality flags, not a closed loop, radius at least 50 ft",
        "total_curves": sum(p["curves"] for p in packs),
        "total_bytes": sum(p["bytes"] for p in packs),
        "packs": packs,
    }
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(manifest, separators=(",", ":")))
    print(args.out, len(packs), args.out.stat().st_size)


if __name__ == "__main__":
    main()
