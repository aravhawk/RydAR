#!/usr/bin/env python3
"""Regression check for five clean, constant-pace drives with uncovered group members."""

import argparse
from pathlib import Path
import re
import subprocess
import sys
import tempfile

from corpus_expected import PACE, observe
from corpus_replay import SQLITE_AR, read_rows
from corpus_smoke import make_drive


CASES = (
    ("hi-tantalus", "15003-4-502"),
    ("mt-beartooth", "30009-12-113181"),
    ("ky-red-river-gorge", "21197-17-97011"),
    ("nc-blue-ridge", "37021-17-232286"),
    ("or-pacific-coast", "41041-10-448234"),
)


def heard_meters(line):
    phrase = re.search(r"next (.*?), keep", line)[1]
    miles = {"quarter mile": 0.25, "half mile": 0.5, "mile": 1}
    if phrase in miles:
        return miles[phrase] * 1609.344
    value, unit = phrase.split()
    return float(value) * {"feet": 0.3048, "miles": 1609.344}[unit]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--replay", required=True, type=Path)
    parser.add_argument("--sqlite", required=True, type=Path, help="national reference with pinned curve IDs")
    parser.add_argument("--rydu", required=True, type=Path, help="national pack required by the replay CLI")
    args = parser.parse_args()

    failures = 0
    with tempfile.TemporaryDirectory(prefix="grouped-coverage-") as directory:
        path = Path(directory)
        subprocess.run(
            [sys.executable, str(Path(__file__).with_name("corpus_routes.py")), "--reference",
             str(args.sqlite), "--arkansas", str(SQLITE_AR), "--out", str(path), "--only", *(seed for seed, _ in CASES)],
            check=True, stdout=subprocess.DEVNULL,
        )
        routes = {row["id"]: row for row in read_rows(path / "routes.jsonl")}
        drives = [make_drive(path / "gpx" / f"{seed}-forward.gpx", False, PACE["speed_mps"]) for seed, _ in CASES]
        for (seed, member), events in zip(CASES, observe(args, "old", path, drives), strict=True):
            route = f"{seed}-forward"
            station = routes[route]["curve_spans"][member][0]["entry_m"]
            prior_cues = [event for event in events if member in event["curve_ids"] and event["station_m"] < station]
            covering = [
                event for event in prior_cues if len(event["curve_ids"]) == 1
                or event["station_m"] + heard_meters(event["line"]) >= station
            ]
            if covering:
                detail = f"covered at {covering[0]['station_m']:.0f} m: {covering[0]['line']}"
            else:
                failures += 1
                detail = "not covered; " + "; ".join(f"{e['station_m']:.0f} m: {e['line']}" for e in prior_cues)
            print(f"{route}, {member}, entry {station:.1f} m: {detail}", flush=True)
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
