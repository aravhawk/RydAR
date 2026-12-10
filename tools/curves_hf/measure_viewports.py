#!/usr/bin/env python3
import argparse
import gzip
import json
import math
from pathlib import Path
import zlib

from build_tiles import SCALE, array_items, compact, header, tile_path


CENTRES = {
    "Los Angeles": (-118.2437, 34.0522),
    "New York": (-74.0060, 40.7128),
    "Houston": (-95.3698, 29.7604),
    "Denver": (-104.9903, 39.7392),
    "Atlanta": (-84.3880, 33.7490),
    "Providence": (-71.4128, 41.8240),
    "Rural Montana": (-110.7300, 47.1250),
    "Rural Nevada": (-116.9270, 39.6590),
}
SCREENS = {"Phone (390×844)": (390, 844), "Desktop (1280×800)": (1280, 800)}


def viewport(lon, lat, z, width, height):
    world_px = 512 * 2**z
    d_lon = width / world_px * 180
    my = math.asinh(math.tan(math.radians(lat)))
    d_my = height / world_px * math.pi
    south = math.degrees(math.atan(math.sinh(my - d_my)))
    north = math.degrees(math.atan(math.sinh(my + d_my)))
    return lon - d_lon, south, lon + d_lon, north


def intersects(a, b):
    return a[0] <= b[2] and b[0] <= a[2] and a[1] <= b[3] and b[1] <= a[3]


def geojson_size(out, tiles):
    bytes_total = 0
    for z, x, y, n, *_ in tiles:
        encoder = zlib.compressobj(level=9, wbits=31)
        bytes_total += len(encoder.compress(b'{"type":"FeatureCollection","features":['))
        with gzip.open(tile_path(out, z, x, y), "rt", encoding="utf-8") as stream:
            for i, row in enumerate(array_items(stream, header(z, x, y, n), "}")):
                coords = []
                lon = lat = 0
                for dx, dy in zip(row[-1][::2], row[-1][1::2]):
                    lon += dx
                    lat += dy
                    coords.append([lon / SCALE, lat / SCALE])
                feature = {"type": "Feature",
                           "properties": dict(zip(("id", "county", "radius_ft", "deflection_deg", "surface", "road"), row)),
                           "geometry": {"type": "LineString", "coordinates": coords}}
                bytes_total += len(encoder.compress((b"," if i else b"") + compact(feature)))
        bytes_total += len(encoder.compress(b"]}")) + len(encoder.flush())
    return bytes_total


def main():
    parser = argparse.ArgumentParser(description="Measure MapLibre viewport downloads for a built tile directory")
    parser.add_argument("out", type=Path)
    parser.add_argument("--compare-geojson", action="store_true", help="also gzip the same curves as GeoJSON per leaf")
    args = parser.parse_args()
    manifest = json.loads((args.out / "manifest.json").read_bytes())
    tiles = manifest["tiles"]
    print("North-up MapLibre view (512 CSS px/world tile at each zoom); cells show tiles / curves / compressed MB.")
    print("\n| Centre | Screen | z9 | z10 | z11 | z12 | z13 |")
    print("|---|---|---:|---:|---:|---:|---:|")
    for name, (lon, lat) in CENTRES.items():
        for screen, (width, height) in SCREENS.items():
            results = []
            for z in (9, 10, 11, 12, 13):
                bounds = viewport(lon, lat, z, width, height)
                visible = [tile for tile in tiles if intersects(bounds, tile[6:])]
                results.append(f"{len(visible)} / {sum(t[3] for t in visible):,} / {sum(t[4] for t in visible) / 1e6:.3f}")
            print("| " + " | ".join((name, screen, *results)) + " |")
    if args.compare_geojson and manifest["totals"]["curves"]:
        n = manifest["totals"]["curves"]
        small = manifest["totals"]["bytes"]
        large = geojson_size(args.out, tiles)
        print(f"\nSame {n:,} curves and leaves ({', '.join(manifest['states'])}), gzip level 9: "
              f"compact {small:,} bytes ({small / n:.2f} B/curve); "
              f"GeoJSON {large:,} bytes ({large / n:.2f} B/curve); "
              f"compact is {1 - small / large:.1%} smaller.")


if __name__ == "__main__":
    main()
