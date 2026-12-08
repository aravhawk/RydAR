#!/usr/bin/env python3
"""Resample and repeat a GPX route for simulator playback (WS19).

  python3 tools/mac/make_long_gpx.py fixtures/haden-rd.gpx OUT.gpx --step 15 [--legs 4]

Why --step: on Xcode 27.2 (iOS 27.2 simulator) `simctl location start --speed=S --interval=1` issued one fix per waypoint
per second, so a route with waypoints 10 m apart moved at 10 m/s while Core Location reported S. Resampling to
step = speed x interval makes both readings agree (one fix per second, S metres apart).

Each leg is the whole road, alternating direction (--legs 4 at 14.35 m/s is about 600 s). Synthetic input only.
"""
import argparse
import math
import xml.etree.ElementTree as ET

parser = argparse.ArgumentParser()
parser.add_argument("src")
parser.add_argument("out")
parser.add_argument("--legs", type=int, default=1)
parser.add_argument("--step", type=float, default=0.0, help="metres between emitted waypoints (0 keeps the originals)")
args = parser.parse_args()
ns = "{http://www.topografix.com/GPX/1/1}"
points = [(float(p.attrib["lat"]), float(p.attrib["lon"])) for p in ET.parse(args.src).getroot().findall(ns + "wpt")]
M = 111320.0


def resample(pts, step):
    out = [pts[0]]
    carry = step
    for (la, lo), (lb, lb2) in zip(pts, pts[1:]):
        dy = (lb - la) * M
        dx = (lb2 - lo) * M * math.cos(math.radians(la))
        length = math.hypot(dx, dy)
        pos = carry
        while pos <= length:
            f = pos / length
            out.append((la + (lb - la) * f, lo + (lb2 - lo) * f))
            pos += step
        carry = pos - length
    return out


route = []
for leg in range(args.legs):
    leg_points = points if leg % 2 == 0 else points[::-1]
    route += resample(leg_points, args.step) if args.step else leg_points
with open(args.out, "w") as f:
    f.write('<?xml version="1.0" encoding="utf-8"?>\n<gpx xmlns="http://www.topografix.com/GPX/1/1" version="1.1" creator="RydAR WS19">\n')
    f.write(f"  <metadata><name>{args.src} x{args.legs} step {args.step}</name></metadata>\n")
    for lat, lon in route:
        f.write(f'  <wpt lat="{lat:.9f}" lon="{lon:.9f}"><ele>350</ele></wpt>\n')
    f.write("</gpx>\n")
print(len(route), "waypoints")
