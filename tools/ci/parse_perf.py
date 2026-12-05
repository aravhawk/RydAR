#!/usr/bin/env python3
"""Pulls the XCTest 'measured [...]' lines out of an xcodebuild log into JSON.

  parse_perf.py build/perf.log --out build/ws18/perf.json
"""
import argparse
import json
import re
from pathlib import Path

LINE = re.compile(r"Test Case '-\[(?P<case>[^\]]+)\]' measured \[(?P<metric>[^,\]]+), (?P<unit>[^\]]+)\] average: (?P<avg>[-\d.]+), relative standard deviation: (?P<rsd>[-\d.]+)%, values: \[(?P<values>[^\]]*)\]")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("log", type=Path)
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()
    rows = []
    for match in LINE.finditer(args.log.read_text(errors="replace")):
        rows.append({"test": match["case"].split(" ")[-1], "metric": match["metric"], "unit": match["unit"], "average": float(match["avg"]),
                     "rsd_percent": float(match["rsd"]), "values": [float(v) for v in match["values"].split(",") if v.strip()]})
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(rows, indent=2) + "\n")
    for row in rows:
        print(f"{row['test']:45s} {row['metric']:32s} {row['average']:>12.3f} {row['unit']}  (rsd {row['rsd_percent']}%)")
    if not rows:
        print("no measured lines found")


if __name__ == "__main__":
    main()
