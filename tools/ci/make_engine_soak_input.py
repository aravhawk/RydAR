#!/usr/bin/env python3
import argparse
import bisect
import math
import xml.etree.ElementTree as ET
from pathlib import Path


def north_east(a, b):
    return (b[0] - a[0]) * 111320, (b[1] - a[1]) * 111320 * math.cos(math.radians(a[0]))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("gpx", type=Path)
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    files = sorted(args.gpx.glob("*.gpx"))
    if len(files) != 42:
        parser.error(f"expected the 42 pinned corpus tracks, got {len(files)}")
    files += [Path("fixtures/old-wire-approach.gpx"), Path("fixtures/haden-rd.gpx")]
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with args.out.open("w") as file:
        for gpx in files:
            points = [(float(w.attrib["lat"]), float(w.attrib["lon"])) for w in ET.parse(gpx).iterfind(".//{*}wpt")]
            distances = [0.0]
            for a, b in zip(points, points[1:]):
                distances.append(distances[-1] + math.hypot(*north_east(a, b)))
            speed = {"old-wire-approach": 10, "haden-rd": 15}.get(gpx.stem, 12)
            for second in range(math.ceil(distances[-1] / speed)):
                distance = second * speed
                index = bisect.bisect_right(distances, distance) - 1
                a, b = points[index:index + 2]
                weight = (distance - distances[index]) / (distances[index + 1] - distances[index])
                north, east = north_east(a, b)
                course = math.degrees(math.atan2(east, north)) % 360
                lat = a[0] + weight * (b[0] - a[0])
                lon = a[1] + weight * (b[1] - a[1])
                file.write(f"{lat:.9f}\t{lon:.9f}\t{speed}\t{course:.6f}\n")


if __name__ == "__main__":
    main()
