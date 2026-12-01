#!/usr/bin/env python3
"""Make a small offline input from the checked-in Arkansas simulator fixtures."""

import argparse
import json
import math
from pathlib import Path
import xml.etree.ElementTree as ET


def make_drive(path, reverse, speed):
    points = [(float(p.attrib["lat"]), float(p.attrib["lon"]))
              for p in ET.parse(path).getroot().iter() if p.tag.split("}")[-1] == "wpt"]
    if reverse:
        points.reverse()
    fixes, station, t = [], 0.0, 0
    for (lat, lon), (next_lat, next_lon) in zip(points, points[1:]):
        east = (next_lon - lon) * 111320 * math.cos(math.radians(lat))
        north = (next_lat - lat) * 111320
        length = math.hypot(east, north)
        course = math.degrees(math.atan2(east, north)) % 360
        while t * speed < station + length:
            fraction = (t * speed - station) / length
            fixes.append({"lat": lat + (next_lat - lat) * fraction, "lon": lon + (next_lon - lon) * fraction,
                          "t": t, "s_m": t * speed, "speed": speed, "course": course,
                          "age": 0, "hacc": 5, "sacc": 1})
            t += 1
        station += length
    return {"id": f"{path.stem}-{'reverse' if reverse else 'forward'}-{speed}", "state": "AR", "km": station / 1000,
            "scenario": "CI simulator fixture", "fixes": fixes}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument("gpx", nargs="+", type=Path)
    args = parser.parse_args()
    with args.out.open("w") as out:
        for path in args.gpx:
            for reverse in (False, True):
                for speed in (15, 22):
                    drive = make_drive(path, reverse, speed)
                    if not drive["fixes"]:
                        parser.error(f"{path} has no driveable waypoints")
                    out.write(json.dumps(drive, separators=(",", ":")) + "\n")


if __name__ == "__main__":
    main()
