#!/usr/bin/env python3
"""Hosted Release map-drive sampler; uses kernel limits when verified, otherwise a sampled kill guard."""

import argparse
import csv
from datetime import datetime
import json
import os
from pathlib import Path
import re
import signal
import statistics
import subprocess
import time
import xml.etree.ElementTree as ET

from simulator_soak import generate

MIB = 2**20
BUDGET = 400
SEGMENT = 600
ROUTES = (
    "ar-mo-bella-vista-forward", "az-oak-creek-forward", "il-chicago-forward",
    "co-lookout-mountain-forward", "fl-miami-forward", "wa-deception-pass-forward",
    "ny-manhattan-forward", "ok-talimena-forward", "or-pacific-coast-forward",
    "ma-boston-forward", "nc-blue-ridge-forward", "wy-yellowstone-forward",
)


def run(*args, timeout=15):
    proc = subprocess.run(args, text=True, capture_output=True, timeout=timeout)
    return {"argv": list(args), "returncode": proc.returncode, "output": (proc.stdout + proc.stderr).strip()}


def check(*args):
    result = run(*args)
    if result["returncode"]:
        raise RuntimeError(str(result))
    return result["output"]


def prepare(out):
    subprocess.run(["python3", "tools/replay/corpus_routes.py", "--gpx-only", "--out", str(out / "corpus")], check=True)
    for name in ROUTES:
        generate(out / "corpus/gpx" / f"{name}.gpx", out / "routes" / f"{name}.gpx", SEGMENT + 120)


def budget(helper, pid):
    test_mib = 64
    with subprocess.Popen([helper, "probe", str(2 * test_mib)], stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as probe:
        if probe.stdout.readline().strip() != "ready":
            raise RuntimeError("Memory probe did not start")
        control = run("sudo", "-n", helper, "limit", str(probe.pid), str(test_mib))
        probe.communicate("g", timeout=20)
        control["probe_returncode"] = probe.returncode
    actual = run("sudo", "-n", helper, "limit", str(pid), str(BUDGET))
    native = (not control["returncode"] and control["probe_returncode"] == -signal.SIGKILL
              and not actual["returncode"])
    return {"kernel_enforcement_verified": native, "control": control, "app": actual,
            "mode": "fatal-kernel-task-limit" if native else "sampled-phys-footprint-sigkill"}


def player(udid, path, log):
    points = [(p.attrib["lat"], p.attrib["lon"]) for p in ET.parse(path).findall(".//wpt")]
    lat, lon = points[0]
    check("xcrun", "simctl", "location", udid, "clear")
    check("xcrun", "simctl", "location", udid, "set", f"{lat},{lon}")
    stream = path.with_suffix(".txt")
    stream.write_text("".join(f"{a},{b}\n" for a, b in points))
    with stream.open() as locations:
        return subprocess.Popen(["xcrun", "simctl", "location", udid, "start", "--speed=10",
                                 "--interval=1", "-"], stdin=locations, stdout=log, stderr=log)


def warn(udid, out):
    results = [run(str(out / "ws24_memory_warning"), check("xcode-select", "-p"), udid)]
    if results[0]["returncode"]:
        results.append(run("xcrun", "simctl", "spawn", udid, "notifyutil", "-p", "UISimulatedMemoryWarningNotification"))
    return results


def measure(mode, seconds, udid, out, soak):
    soak.mkdir(parents=True, exist_ok=True)
    summary = {"mode": mode, "seconds": seconds, "started_local": datetime.now().isoformat(timespec="seconds"),
               "budget_mib": BUDGET if mode == "budget" else None, "warnings": [], "segments": [], "errors": []}
    helper = str(out / "ws24_footprint")
    playback = profile = None
    rows = []
    try:
        binary = check("xcrun", "simctl", "get_app_container", udid, "org.rydar.app", "app") + "/RydAR"
        signature = "^" + re.escape(binary) + "([[:space:]]|$)"
        pid, = check("pgrep", "-f", signature).split()
        summary["pid"] = int(pid)
        if mode == "budget":
            summary["enforcement"] = budget(helper, pid)
            print(summary["enforcement"], flush=True)
        with (soak / "process.csv").open("w", newline="", buffering=1) as csvfile, \
                (soak / "playback.log").open("w") as playback_log:
            writer = csv.writer(csvfile)
            writer.writerow(("elapsed_s", "pid", "physical_footprint_bytes", "lifetime_peak_bytes"))
            start = time.monotonic()
            warning_at = {3600, 5400} if mode == "budget" else set()
            route_seconds = seconds if mode == "budget" else seconds - 120
            segments = {offset + (120 if offset in warning_at else 0): route
                        for offset, route in zip(range(0, route_seconds, SEGMENT), ROUTES)}
            for tick in range(seconds + 1):
                time.sleep(max(0, start + tick - time.monotonic()))
                if tick in segments:
                    if playback and playback.poll() is None:
                        playback.terminate()
                        playback.wait(timeout=10)
                    route = segments[tick]
                    playback = player(udid, out / "routes" / f"{route}.gpx", playback_log)
                    summary["segments"].append({"tick_s": tick, "route": route})
                if tick == 0 and mode == "instruments":
                    profile = subprocess.Popen(["python3", "tools/ci/ws24_instruments.py", "--pid", pid,
                                                "--seconds", str(route_seconds), "--out", str(out / "instruments")],
                                               env={**os.environ, "SIMULATOR_UDID": udid})
                if playback and playback.poll() is not None:
                    raise RuntimeError(f"simctl location exited {playback.returncode}")
                footprint, peak = map(int, check(helper, "sample", pid).split())
                elapsed = round(time.monotonic() - start, 3)
                rows.append((elapsed, int(pid), footprint, peak))
                writer.writerow(rows[-1])
                if mode == "budget" and footprint >= BUDGET * MIB:
                    if not summary["enforcement"]["kernel_enforcement_verified"]:
                        os.kill(int(pid), signal.SIGKILL)
                    raise RuntimeError(f"Sampled footprint crossed {BUDGET} MiB")
                if tick in warning_at:
                    try:
                        results = warn(udid, out)
                    except subprocess.SubprocessError as error:
                        results = [{"error": str(error)}]
                    summary["warnings"].append({"sent_elapsed_s": elapsed, "commands": results})
            summary["same_pid_at_end"] = check("pgrep", "-f", signature) == pid
            summary["last_playback_returncode"] = playback.poll()
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        summary["errors"].append(str(error))
    finally:
        if playback and playback.poll() is None:
            playback.terminate()
        if profile:
            summary["instruments_pid"] = profile.pid
        summary["ended_local"] = datetime.now().isoformat(timespec="seconds")
        warm = [row for row in rows if row[0] >= min(300, seconds / 4)]
        offsets = [(b[0] - a[0]) for a, b in zip(rows, rows[1:])]
        summary.update(samples=len(rows), sample_max_gap_s=max(offsets, default=None),
                       first_footprint_mib=rows[0][2] / MIB if rows else None,
                       end_footprint_mib=rows[-1][2] / MIB if rows else None,
                       max_footprint_mib=max((r[2] / MIB for r in rows), default=None),
                       lifetime_peak_mib=max((r[3] / MIB for r in rows), default=None),
                       footprint_slope_mib_h=statistics.linear_regression([r[0] / 3600 for r in warm],
                                                                         [r[2] / MIB for r in warm]).slope
                       if len(warm) > 1 else None)
        for warning in summary["warnings"]:
            at = warning["sent_elapsed_s"]
            for name, low, high in (("before", -30, 0), ("after", 5, 35), ("after_5m", 270, 330)):
                window = [r[2] / MIB for r in rows if low <= r[0] - at <= high]
                warning[f"{name}_median_mib"] = statistics.median(window) if window else None
        summary["passed"] = (not summary["errors"] and summary.get("same_pid_at_end", False)
                             and len(rows) == seconds + 1 and summary.get("last_playback_returncode") is None
                             and (mode != "budget" or summary["lifetime_peak_mib"] < BUDGET))
        pending = soak / "process-summary.tmp"
        pending.write_text(json.dumps(summary, indent=2) + "\n")
        pending.replace(soak / "process-summary.json")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=["prepare", "budget", "instruments"])
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--soak", type=Path)
    parser.add_argument("--udid")
    parser.add_argument("--seconds", type=int)
    args = parser.parse_args()
    if args.mode == "prepare":
        prepare(args.out)
    else:
        measure(args.mode, args.seconds, args.udid, args.out, args.soak)
