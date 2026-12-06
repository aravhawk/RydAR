#!/usr/bin/env python3
"""App to CSV to analysis check, for CSVs exported by StudyEndToEndTests (ios/RydARTests/StudyEndToEndTests.swift).

That XCTest drives the real TripEngine along fixtures/haden-rd.gpx with four simulated drivers, eight randomized
trips each, and a simulated driver who eases off by 2.0 m/s after a spoken warning. It writes one CSV per driver
to build/study-e2e/. This script checks the files are what the app promises, runs analyze_study.py on them, and
checks the estimate lands near the injected response (2.0 m/s = 4.47 mph slower with warnings on).

Usage:
    python3 tools/study/check_e2e.py build/study-e2e --out build/study-e2e/report
The same files from a Linux run are committed in tools/study/fixtures/e2e, so pytest covers the chain without a Mac.
"""
import argparse
import csv
import glob
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import analyze_study as an  # noqa: E402

INJECTED_MPH = 2.0 * 2.23694
DRIVERS, TRIPS_PER_DRIVER, CURVES = 4, 8, 4
ADVISORY = {"007-517-1496": 10, "007-517-1495": 17, "007-517-1492": 13, "007-517-1491": 12}


def check_files(paths):
    problems = []
    if len(paths) != DRIVERS:
        problems.append(f"expected {DRIVERS} driver files, found {len(paths)}")
    for path in paths:
        with open(path, newline="") as handle:
            reader = csv.DictReader(handle)
            if reader.fieldnames != an.COLUMNS:
                problems.append(f"{path}: header differs from the app's StudyCSV.columns")
                continue
            rows = list(reader)
        name = os.path.basename(path)
        if len(rows) != TRIPS_PER_DRIVER * CURVES:
            problems.append(f"{name}: {len(rows)} rows, expected {TRIPS_PER_DRIVER * CURVES}")
        muted = [r for r in rows if r["condition"] == "muted"]
        if len(muted) != len(rows) // 2:
            problems.append(f"{name}: {len(muted)} muted rows of {len(rows)}; blocks of two should balance the arms")
        trips = {}
        for r in rows:
            trips.setdefault(r["trip_id"], set()).add(r["condition"])
        if len(trips) != TRIPS_PER_DRIVER or any(len(v) != 1 for v in trips.values()):
            problems.append(f"{name}: each of {TRIPS_PER_DRIVER} trips must have exactly one condition")
        for r in rows:
            if r["assignment_method"] != "randomized" or not r["assignment_seed"]:
                problems.append(f"{name}: randomized rows must carry a seed")
            if r["warning_triggered"] != "1" or not r["warning_distance_m"] or not r["warning_speed_mph"]:
                problems.append(f"{name}: {r['condition']} pass {r['curve_id']} lacks a warning point")
            if r["driver_mode"] != "adult" or not r["hour_utc"].endswith(":00:00Z"):
                problems.append(f"{name}: driver_mode/hour_utc not as exported by the app")
            if ADVISORY.get(r["curve_id"]) != int(r["advisory_mph"]):
                problems.append(f"{name}: advisory {r['advisory_mph']} for {r['curve_id']}")
            if not r["entry_speed_mph"] or not r["min_speed_mph"] or float(r["min_speed_mph"]) > float(r["entry_speed_mph"]) + 1e-6:
                problems.append(f"{name}: entry/min speed missing or inconsistent")
    return problems


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("directory")
    parser.add_argument("--out", default=None, help="report directory (default: DIRECTORY/report)")
    parser.add_argument("--plots", action="store_true")
    args = parser.parse_args(argv)
    paths = sorted(glob.glob(os.path.join(args.directory, "driver_*.csv")))
    problems = check_files(paths)
    report = an.run(paths, args.out or os.path.join(args.directory, "report"),
                    "SIMULATED DRIVERS driving the real app pipeline: pipeline check, not study results",
                    boot=1000, perms=500, plots=args.plots) if paths else None
    if report:
        warned = report["results"]["entry_over_advisory_warned"]
        reduction = report["results"]["warning_to_entry_reduction"]
        ci = warned["within_curve_cr1_driver"]
        print(json.dumps({"effect_mph": warned["within_curve_effect"], "driver_ci": [ci["lo"], ci["hi"]],
                          "injected_mph": -INJECTED_MPH, "warning_to_entry_mph": reduction["within_curve_effect"],
                          "passes": warned["n_passes"], "drivers": warned["n_drivers"]}, indent=2))
        if abs(warned["within_curve_effect"] + INJECTED_MPH) > 1.0:
            problems.append(f"estimate {warned['within_curve_effect']:.2f} mph is not within 1 mph of the injected {-INJECTED_MPH:.2f}")
        if not ci["hi"] < 0:
            problems.append("driver-clustered interval does not exclude zero")
        if warned["n_on"] != warned["n_muted"]:
            problems.append("arms are not balanced")
    for problem in problems:
        print("FAIL:", problem)
    print("OK" if not problems else f"{len(problems)} problem(s)")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
