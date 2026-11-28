#!/usr/bin/env python3
"""Fetch OpenStreetMap advisory-speed nodes for Arkansas into the signs CSV format.

    python3 tools/advisory_validation/fetch_osm_advisory.py -o tools/advisory_validation/data/osm_arkansas_advisory.csv

Data: OpenStreetMap contributors, ODbL 1.0 (https://www.openstreetmap.org/copyright). Nodes tagged
maxspeed:advisory (or a traffic_sign value naming the W13-1 advisory-speed plaque) inside Arkansas, from the
Overpass API. These are volunteer-mapped signs: some are curve advisories, some are ramp or intersection
advisories, positions are only as good as the mapper's. OSM direction on a sign is the way the sign faces, which is
not the travel direction, so it is kept in notes and the heading column is left blank (distance-only matching). They are public
and legitimately usable but they are not field-verified, so results from them are indicative only.
"""
from __future__ import annotations

import argparse
import csv
import json
import re
import sys
import urllib.parse
import urllib.request
from pathlib import Path

QUERY = """[out:json][timeout:180];
area["ISO3166-2"="US-AR"]->.a;
( node(area.a)["maxspeed:advisory"]; node(area.a)["traffic_sign"~"W13-1"]; );
out;"""
URL = "https://overpass-api.de/api/interpreter"
UA = "rydar-advisory-validation/0.1 (https://github.com/aravhawk/rydar)"


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("-o", "--out", type=Path, required=True)
    ap.add_argument("--raw", type=Path, help="also save the raw Overpass JSON here")
    a = ap.parse_args(argv)
    req = urllib.request.Request(URL, data=("data=" + urllib.parse.quote(QUERY)).encode(), headers={"User-Agent": UA, "Accept": "*/*"})
    with urllib.request.urlopen(req, timeout=240) as r:
        payload = json.load(r)
    if a.raw:
        a.raw.write_text(json.dumps(payload))
    rows, skipped = [], 0
    for el in payload["elements"]:
        tags = el.get("tags", {})
        m = re.match(r"^\s*(\d{1,3})\s*(mph)?\s*$", tags.get("maxspeed:advisory", ""))
        if not m:
            skipped += 1
            continue
        d = tags.get("direction", "")
        heading = ""
        rows.append(dict(lat=f"{el['lat']:.7f}", lon=f"{el['lon']:.7f}", advisory_mph=m.group(1), photo_filename=f"osm_node_{el['id']}",
                         heading=heading, notes="traffic_sign=" + tags.get("traffic_sign", "") + ("; osm_direction=" + d if d else "")))
    rows.sort(key=lambda r: r["photo_filename"])
    a.out.parent.mkdir(parents=True, exist_ok=True)
    with open(a.out, "w", newline="") as f:
        f.write("# Source: OpenStreetMap contributors (ODbL 1.0), Overpass API. Volunteer-mapped advisory-speed nodes, not field-verified.\n")
        w = csv.DictWriter(f, fieldnames=["lat", "lon", "advisory_mph", "photo_filename", "heading", "notes"], lineterminator="\n")
        w.writeheader()
        w.writerows(rows)
    print(f"{len(rows)} nodes written, {skipped} skipped (advisory value not a plain number)", file=sys.stderr)


if __name__ == "__main__":
    main()
