#!/usr/bin/env python3
"""Per-state and per-county curve counts for the website and the report, from the built RYDC packs.

  python3 tools/osm/make_counts.py [--out data/county-counts.json]

A pack stores one group per county (prefix = 5 digit county FIPS, name = Census county name) with the number
of curves in it, so these counts are exactly what the app can warn from in each county. Counties
are assigned by each curve's sharpest point against Census 2023 cartographic county outlines
(tools/osm/build_state.py: assign_counties). A county with no curve is absent, not zero.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "compact"))
import download  # noqa: E402
import rydc  # noqa: E402
import states  # noqa: E402

REPO = Path(__file__).resolve().parents[2]
PACK_WORK = Path(os.environ.get("RYDAR_PACK_WORK", download.WORK))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", type=Path, default=REPO / "data" / "county-counts.json")
    args = parser.parse_args()
    result = {}
    for code in states.STATES:
        pack_path = PACK_WORK / "packs" / "rydc" / f"{code}.rydc"
        if not pack_path.exists():
            continue
        pack = rydc.read_pack(str(pack_path))
        counties = sorted(
            ({"fips": prefix, "name": county, "curves": count} for prefix, county, *_, count in pack.groups),
            key=lambda c: c["fips"],
        )
        result[code] = {"name": states.STATES[code][0], "curves": sum(c["curves"] for c in counties), "counties": counties}
    out = {
        "generated": time.strftime("%Y-%m-%d", time.gmtime()),
        "curve_definition": "radius under 600 ft at the sharpest point, no quality flags, not a closed loop, radius at least 50 ft, not a ramp or private road",
        "source": "OpenStreetMap via Geofabrik, county by Census 2023 cartographic boundary (500k)",
        "total_curves": sum(s["curves"] for s in result.values()),
        "total_counties_with_curves": sum(len(s["counties"]) for s in result.values()),
        "states": result,
    }
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(out, separators=(",", ":")))
    print(args.out, out["total_curves"], out["total_counties_with_curves"], args.out.stat().st_size)


if __name__ == "__main__":
    main()
