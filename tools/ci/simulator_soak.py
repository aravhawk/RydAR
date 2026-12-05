#!/usr/bin/env python3
"""Generate repeatable simulator playback and sample one unsigned Release process."""

import argparse
import csv
import json
import math
import re
import statistics
import subprocess
import time
import xml.etree.ElementTree as ET
from pathlib import Path

FOOTPRINT = re.compile(r"(?im)^\s*Physical footprint:\s*([\d.]+)\s*([KMGT]?)B?\b")


def command(*args):
    return subprocess.run(args, check=True, timeout=20, text=True, capture_output=True).stdout


def generate(source, out, seconds, speed=10):
    points = [(float(p.attrib["lat"]), float(p.attrib["lon"]))
              for p in ET.parse(source).findall(".//{*}wpt")]
    dist = [0.0]
    for (a, b), (c, d) in zip(points, points[1:]):
        dist.append(dist[-1] + 111320 * math.hypot(c - a, (d - b) * math.cos(math.radians(a))))
    if len(points) < 2 or dist[-1] <= speed:
        raise ValueError("Source GPX is too short")
    out.parent.mkdir(parents=True, exist_ok=True)
    gpx = ET.Element("gpx", version="1.1", creator="RydAR simulator soak")
    index = 0
    for second in range(seconds + 121):
        phase = second * speed % (2 * dist[-1])
        offset = min(phase, 2 * dist[-1] - phase)
        while index + 1 < len(points) - 1 and dist[index + 1] < offset:
            index += 1
        while index > 0 and dist[index] > offset:
            index -= 1
        fraction = (offset - dist[index]) / (dist[index + 1] - dist[index])
        a, b = points[index]
        c, d = points[index + 1]
        ET.SubElement(gpx, "wpt", lat=f"{a + (c - a) * fraction:.8f}", lon=f"{b + (d - b) * fraction:.8f}")
    ET.ElementTree(gpx).write(out, encoding="utf-8", xml_declaration=True)


def footprint_mib(text):
    match = FOOTPRINT.search(text)
    if not match:
        raise ValueError("vmmap did not report physical footprint")
    value, unit = match.groups()
    return float(value) * 1024 ** (["", "K", "M", "G", "T"].index(unit.upper()) - 2)


def sample(pid):
    rss, cpu = command("ps", "-p", str(pid), "-o", "rss=", "-o", "%cpu=").split()
    threads = len(command("ps", "-M", "-p", str(pid)).splitlines()) - 1
    fds = sum(bool(re.fullmatch(r"f\d+", line)) for line in command("lsof", "-p", str(pid), "-F", "f").splitlines())
    footprint = footprint_mib(command("vmmap", "-summary", str(pid)))
    if threads <= 0 or fds <= 0 or footprint <= 0:
        raise ValueError("Invalid process sample")
    return footprint, int(rss) / 1024, float(cpu), threads, fds


def measure(out, seconds):
    out.mkdir(parents=True, exist_ok=True)
    start = time.monotonic()
    rows, failures = [], []
    pid = None
    with (out / "process.csv").open("w", newline="", buffering=1) as stream:
        writer = csv.writer(stream)
        writer.writerow(("elapsed_s", "pid", "footprint_mib", "rss_mib", "cpu_percent", "threads", "fds"))
        for tick in range(0, seconds + 1, 30):
            time.sleep(max(0, start + tick - time.monotonic()))
            try:
                current, = command("pgrep", "-f", r"/RydAR\.app/RydAR([[:space:]]|$)").split()
                if pid is not None and current != pid:
                    raise ValueError(f"App PID changed from {pid} to {current}")
                pid = current
                row = (round(time.monotonic() - start, 2), int(pid), *sample(pid))
                writer.writerow(row)
                rows.append(row)
            except (ValueError, subprocess.SubprocessError) as error:
                failures.append({"tick_s": tick, "error": str(error)})
    warm = [row for row in rows if row[0] >= min(300, seconds / 4)]
    slope = statistics.linear_regression([r[0] / 3600 for r in warm], [r[2] for r in warm]).slope if len(warm) > 1 else None
    peak = max((r[2] for r in rows), default=None)
    summary = {"seconds": seconds, "samples": len(rows), "errors": failures, "footprint_slope_mib_h": slope,
               "max_footprint_mib": peak, "max_rss_mib": max((r[3] for r in rows), default=None),
               "max_cpu_percent": max((r[4] for r in rows), default=None),
               "max_threads": max((r[5] for r in rows), default=None), "max_fds": max((r[6] for r in rows), default=None),
               "passed": not failures and slope is not None and slope <= 32 and peak is not None and peak <= 512}
    pending = out / "process-summary.tmp"
    pending.write_text(json.dumps(summary, indent=2) + "\n")
    pending.replace(out / "process-summary.json")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["route", "sample"])
    parser.add_argument("--seconds", type=int, required=True)
    parser.add_argument("--source", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    if args.action == "route":
        generate(args.source, args.out, args.seconds)
    else:
        measure(args.out, args.seconds)
