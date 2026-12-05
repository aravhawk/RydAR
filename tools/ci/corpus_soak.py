"""Build a segmented MapKit workload and measure one simulator app process."""

import argparse
import bisect
import csv
import json
import math
from pathlib import Path
import statistics
import subprocess
from concurrent.futures import ThreadPoolExecutor
import time
import xml.etree.ElementTree as ET

ROUTES = (
    "ar-haden-forward", "fl-miami-forward", "nc-blue-ridge-forward",
    "ny-manhattan-forward", "mt-beartooth-forward", "nv-red-rock-forward",
    "or-pacific-coast-forward", "ak-turnagain-arm-forward", "hi-tantalus-forward",
)
SPEED = 18
SAMPLE_SECONDS = 30


def generate(corpus, output, seconds, *, routes=ROUTES, segment_starts=None, padding=90):
    output.mkdir(parents=True, exist_ok=True)
    itinerary = {"seconds": seconds, "speed_mps": SPEED, "segments": []}
    whole = ET.Element("gpx", version="1.1", creator="RydAR simulator soak",
                       xmlns="http://www.topografix.com/GPX/1/1")
    track = ET.SubElement(whole, "trk")
    if segment_starts is None:
        segment_starts = [seconds * index // len(routes) for index in range(len(routes))]
    if len(segment_starts) != len(routes) or sorted(set(segment_starts)) != list(segment_starts):
        raise ValueError("Segment starts must be ordered and unique")
    for index, (name, start, end) in enumerate(zip(routes, segment_starts, [*segment_starts[1:], seconds])):
        source = ET.parse(corpus / f"{name}.gpx")
        points = [(float(p.attrib["lat"]), float(p.attrib["lon"])) for p in source.findall(".//{*}wpt")]
        positions, distances = [points[0]], [0.0]
        for lat, lon in points[1:]:
            a, b = positions[-1]
            distance = 111320 * math.hypot(lat - a, (lon - b) * math.cos(math.radians(a)))
            if distance > 0:
                positions.append((lat, lon))
                distances.append(distances[-1] + distance)
        length = distances[-1]
        if length <= SPEED:
            raise ValueError(f"Source GPX too short: {name}")
        segment = ET.SubElement(track, "trkseg")
        playback = ET.Element("gpx", version="1.1", creator="RydAR simulator soak")
        for second in range(end - start + padding + 1):
            phase = second * SPEED % (2 * length)
            distance = min(phase, 2 * length - phase)
            lo = min(bisect.bisect_right(distances, distance) - 1, len(distances) - 2)
            fraction = (distance - distances[lo]) / (distances[lo + 1] - distances[lo])
            a, b = positions[lo]
            c, d = positions[lo + 1]
            coordinate = {"lat": f"{a + (c - a) * fraction:.8f}", "lon": f"{b + (d - b) * fraction:.8f}"}
            ET.SubElement(playback, "wpt", coordinate)
            if second < end - start:
                ET.SubElement(segment, "trkpt", coordinate)
        filename = f"soak-{index + 1:02d}-{name}"
        ET.ElementTree(playback).write(output / f"{filename}.gpx", encoding="utf-8", xml_declaration=True)
        itinerary["segments"].append({"route": filename, "source": name, "start_s": start, "end_s": end,
                                       "centerline_m": round(length, 1), "first": list(positions[0])})
    ET.ElementTree(whole).write(output / "soak-itinerary.gpx", encoding="utf-8", xml_declaration=True)
    (output / "soak-plan.json").write_text(json.dumps(itinerary, indent=2) + "\n")


def command(*args, timeout=8):
    process = subprocess.run(args, timeout=timeout, check=True, text=True, capture_output=True)
    return process.stdout.strip()


def host_snapshot(out, name):
    result = {"phase": name, "unix_time": time.time()}
    for label, argv in (
        ("vm_stat", ("/usr/bin/vm_stat",)), ("swap", ("/usr/sbin/sysctl", "vm.swapusage")),
        ("memory_pressure", ("/usr/bin/memory_pressure", "-Q")),
        ("pressure_level", ("/usr/sbin/sysctl", "kern.memorystatus_vm_pressure_level")),
        ("memory_bytes", ("/usr/sbin/sysctl", "hw.memsize")),
    ):
        try:
            result[label] = command(*argv)
        except (OSError, subprocess.SubprocessError) as error:
            result[f"{label}_error"] = str(error)
    (out / f"host-memory-{name}.json").write_text(json.dumps(result, indent=2) + "\n")
    return result


def trend(rows, warmup):
    warm = [row for row in rows if row[1] >= warmup]
    if len(warm) < 3:
        return None, None
    x = [row[1] / 3600 for row in warm]
    y = [row[3] for row in warm]
    fit = statistics.linear_regression(x, y)
    mean_x = statistics.mean(x)
    xx = sum((t - mean_x) ** 2 for t in x)
    scores = [(t - mean_x) * (value - fit.intercept - fit.slope * t) for t, value in zip(x, y)]
    lag_count = min(20, len(scores) - 1)
    hac = sum(s * s for s in scores)
    for lag in range(1, lag_count + 1):
        hac += 2 * (1 - lag / (lag_count + 1)) * sum(a * b for a, b in zip(scores[lag:], scores))
    margin = 1.96 * math.sqrt(max(0, hac) * len(x) / (len(x) - 2)) / xx
    return fit.slope, [fit.slope - margin, fit.slope + margin]


def sample(out, seconds, footprint):
    out.mkdir(parents=True, exist_ok=True)
    rows, failures = [], []
    start = time.monotonic()
    with ThreadPoolExecutor(max_workers=1) as background, (out / "process.csv").open("w", newline="", buffering=1) as stream:
        writer = csv.writer(stream)
        writer.writerow(("scheduled_s", "elapsed_s", "pid", "footprint_mib", "rss_mib"))
        host = []
        for tick in range(0, seconds + 1, SAMPLE_SECONDS):
            time.sleep(max(0, start + tick - time.monotonic()))
            if tick in (0, (seconds // (2 * SAMPLE_SECONDS)) * SAMPLE_SECONDS, seconds):
                phase = "start" if tick == 0 else "end" if tick == seconds else "middle"
                host.append(background.submit(host_snapshot, out, phase))
            for attempt in range(3):
                try:
                    pid, = command("/usr/bin/pgrep", "-f", r"/RydAR\.app/RydAR([[:space:]]|$)").split()
                    phys, rss = map(int, command(str(footprint.resolve()), pid, timeout=3).split())
                    row = (tick, round(time.monotonic() - start, 2), int(pid), phys / 2**20, rss / 2**20)
                    if phys <= 0 or rss <= 0:
                        raise ValueError("Invalid footprint or resident size")
                    writer.writerow(row)
                    rows.append(row)
                    break
                except (ValueError, OSError, subprocess.SubprocessError) as error:
                    if attempt == 2:
                        failures.append({"scheduled_s": tick, "error": str(error)})
                    else:
                        time.sleep(0.2)
        host_complete = len(host) == 3 and all(
            {"vm_stat", "swap", "memory_pressure"} <= item.result().keys() for item in host
        )
    warmup = min(300, seconds // 4)
    slope, interval = trend(rows, warmup)
    peak = max((r[3] for r in rows), default=None)
    expected = seconds // SAMPLE_SECONDS + 1
    pids = sorted({r[2] for r in rows})
    summary = {
        "seconds": seconds, "samples": len(rows), "expected_samples": expected, "pids": pids,
        "errors": failures, "host_evidence_complete": host_complete, "warmup_s": warmup,
        "start_footprint_mib": rows[0][3] if rows else None, "end_footprint_mib": rows[-1][3] if rows else None,
        "max_footprint_mib": peak, "max_rss_mib": max((r[4] for r in rows), default=None),
        "footprint_slope_mib_h": slope, "slope_ci95_mib_h": interval,
        "slope_ci_method": "Newey-West, Bartlett weights, up to 20 lags (10 minutes), normal approximation",
        "passed": len(rows) == expected and len(pids) == 1 and host_complete and slope is not None and slope <= 32 and peak <= 512,
    }
    pending = out / "process-summary.tmp"
    pending.write_text(json.dumps(summary, indent=2) + "\n")
    pending.replace(out / "process-summary.json")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=("route", "sample", "host"))
    parser.add_argument("--seconds", type=int, default=7200)
    parser.add_argument("--corpus", type=Path)
    parser.add_argument("--footprint", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    if args.action == "route":
        generate(args.corpus, args.out, args.seconds)
    elif args.action == "sample":
        sample(args.out, args.seconds, args.footprint)
    else:
        args.out.mkdir(parents=True, exist_ok=True)
        host_snapshot(args.out, "job-start")
