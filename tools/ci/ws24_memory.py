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
from corpus_soak import ROUTES, generate

MIB = 2**20
BUDGET = 400
SEGMENT = 600
WARNING_TICKS = {3600, 5400}
OVERLAP = 120
ROOT = Path(__file__).resolve().parents[2]
TOOLS = ROOT / "build/ws24"


def run(*args, timeout=15):
    proc = subprocess.run(args, text=True, capture_output=True, timeout=timeout)
    return {"argv": list(args), "returncode": proc.returncode, "output": (proc.stdout + proc.stderr).strip()}


def check(*args):
    result = run(*args)
    if result["returncode"]:
        raise RuntimeError(str(result))
    return result["output"]


def prepare(mode, seconds, out):
    subprocess.run(["python3", "tools/replay/corpus_routes.py", "--gpx-only", "--out", str(TOOLS / "corpus")], check=True)
    if mode in ("budget", "control"):
        starts = range(0, seconds, SEGMENT)
        routes = [ROUTES[index % len(ROUTES)] for index in range(len(starts))]
        starts = [tick + (OVERLAP if tick in WARNING_TICKS else 0) for tick in starts]
    else:
        starts = list(range(0, seconds - OVERLAP, SEGMENT))
        routes = ROUTES[:len(starts)]
    generate(TOOLS / "corpus/gpx", out, seconds, routes=routes, segment_starts=starts, padding=OVERLAP)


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


def app_pid(udid):
    processes = check("pgrep", "-fl", r"/RydAR\.app/RydAR([[:space:]]|$)").splitlines()
    matches = [p.split(maxsplit=1)[0] for p in processes
               if re.search(r"/CoreSimulator/Devices/" + re.escape(udid) + r"/.*/RydAR\.app/RydAR(?:\s|$)", p)]
    if len(matches) != 1:
        raise RuntimeError(f"Expected one RydAR process in simulator {udid}; found {matches!r}")
    return matches[0]


def warn(udid):
    results = [run(str(TOOLS / "ws24_memory_warning"), check("xcode-select", "-p"), udid)]
    if results[0]["returncode"]:
        results.append(run("xcrun", "simctl", "spawn", udid, "notifyutil", "-p", "UISimulatedMemoryWarningNotification"))
    return results


def arm(mode, udid, out):
    out.mkdir(parents=True, exist_ok=True)
    pid = app_pid(udid)
    enforcement = budget(str(TOOLS / "ws24_footprint"), pid) if mode == "budget" else None
    print(enforcement, flush=True)
    (out / "budget-arm.json").write_text(json.dumps({"pid": int(pid), "enforcement": enforcement}, indent=2) + "\n")


def measure(mode, seconds, udid, soak):
    soak.mkdir(parents=True, exist_ok=True)
    summary = {"mode": mode, "seconds": seconds, "started_local": datetime.now().isoformat(timespec="seconds"),
               "budget_mib": BUDGET if mode == "budget" else None, "warnings": [], "errors": []}
    helper = str(TOOLS / "ws24_footprint")
    profile = None
    rows = []
    try:
        summary.update(json.loads((soak / "budget-arm.json").read_text()))
        pid = str(summary["pid"])
        if app_pid(udid) != pid:
            raise RuntimeError("App PID changed before measurement")
        with (soak / "process.csv").open("w", newline="", buffering=1) as csvfile:
            writer = csv.writer(csvfile)
            writer.writerow(("elapsed_s", "pid", "physical_footprint_bytes", "lifetime_peak_bytes"))
            start = time.monotonic()
            warning_at = WARNING_TICKS if mode == "budget" else set()
            if mode == "instruments":
                profile = subprocess.Popen(["python3", "tools/ci/ws24_instruments.py", "--pid", pid,
                                            "--seconds", str(seconds - OVERLAP), "--out", str(TOOLS / "instruments")],
                                           env={**os.environ, "SIMULATOR_UDID": udid})
            pending = []
            for tick in range(seconds + 1):
                time.sleep(max(0, start + tick - time.monotonic()))
                footprint, peak = map(int, check(helper, "sample", pid).split())
                elapsed = round(time.monotonic() - start, 3)
                rows.append((elapsed, int(pid), footprint, peak))
                writer.writerow(rows[-1])
                if mode == "budget" and footprint >= BUDGET * MIB:
                    if not summary["enforcement"]["kernel_enforcement_verified"]:
                        os.kill(int(pid), signal.SIGKILL)
                    raise RuntimeError(f"Sampled footprint crossed {BUDGET} MiB")
                if tick in warning_at:
                    pending.append((elapsed, subprocess.Popen(["python3", __file__, "warn", "--udid", udid],
                                                              stdout=subprocess.PIPE, text=True)))
            for elapsed, job in pending:
                output, _ = job.communicate(timeout=5)
                summary["warnings"].append({"sent_elapsed_s": elapsed, **json.loads(output)})
            summary["same_pid_at_end"] = app_pid(udid) == pid
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        summary["errors"].append(str(error))
    finally:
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
                             and len(rows) == seconds + 1
                             and (mode != "budget" or summary["lifetime_peak_mib"] < BUDGET))
        pending = soak / "process-summary.tmp"
        pending.write_text(json.dumps(summary, indent=2) + "\n")
        pending.replace(soak / "process-summary.json")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["prepare", "arm", "sample", "warn"])
    parser.add_argument("--mode", choices=["budget", "instruments", "control"])
    parser.add_argument("--out", type=Path)
    parser.add_argument("--udid")
    parser.add_argument("--seconds", type=int)
    args = parser.parse_args()
    if args.action == "prepare":
        prepare(args.mode, args.seconds, args.out)
    elif args.action == "arm":
        arm(args.mode, args.udid, args.out)
    elif args.action == "sample":
        measure(args.mode, args.seconds, args.udid, args.out)
    elif args.action == "warn":
        try:
            print(json.dumps({"commands": warn(args.udid)}))
        except (OSError, RuntimeError, subprocess.SubprocessError) as error:
            print(json.dumps({"error": str(error)}))
