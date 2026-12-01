#!/usr/bin/env python3
"""Check grouped coverage on five constant-pace drives and one faster stress variant."""

import argparse
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

from corpus_expected import PACE, observe
from corpus_replay import SQLITE_AR, read_rows
from corpus_routes import Centerline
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
             str(args.sqlite), "--arkansas", str(SQLITE_AR), "--out", str(path),
             "--variants", "5", "--only", *(seed for seed, _ in CASES)],
            check=True, stdout=subprocess.DEVNULL,
        )
        routes = {row["id"]: row for row in read_rows(path / "routes.jsonl")}
        gpx_paths = [path / "gpx" / f"{seed}-forward.gpx" for seed, _ in CASES]
        drives = [make_drive(gpx, False, PACE["speed_mps"]) for gpx in gpx_paths]
        centerlines = {
            gpx.stem: Centerline([(float(point.attrib["lon"]), float(point.attrib["lat"]))
                                  for point in ET.parse(gpx).findall(".//{*}wpt")])
            for gpx in gpx_paths
        }
        faster = routes["ky-red-river-gorge-forward-p5"]
        cases = [(f"{seed}-forward", member) for seed, member in CASES]
        cases.append((faster["id"], dict(CASES)["ky-red-river-gorge"]))
        drives.append(faster)
        for (route, member), drive, events in zip(cases, drives, observe(args, "old", path, drives), strict=True):
            station = routes[route]["curve_spans"][member][0]["entry_m"]
            prior_cues = []
            for event in events:
                if member not in event["curve_ids"]:
                    continue
                cue_station = event["station_m"]
                if route in centerlines:
                    fix = drive["fixes"][event["fix_index"]]
                    projected = centerlines[route].project((fix["lon"], fix["lat"]), unique=True)
                    if projected is None:
                        raise ValueError(f"{route}: can't project cue at fix {event['fix_index']} onto the centerline")
                    cue_station = projected[0]
                if cue_station < station:
                    prior_cues.append(event | {"station_m": cue_station})
            covering = [
                event for event in prior_cues if len(event["curve_ids"]) == 1
                or (route != faster["id"] and event["station_m"] + heard_meters(event["line"]) >= station)
            ]
            if covering:
                cue = covering[0]
                lead = station - cue["station_m"]
                minimum_lead = max(30, 3 * cue["input_speed_mps"])
                detail = (f"covered at {cue['station_m']:.1f} m (fix {cue['fix_index']}), lead {lead:.1f} m "
                          f"at {cue['input_speed_mps']:.2f} m/s (minimum {minimum_lead:.1f} m): {cue['line']}")
                if lead < minimum_lead:
                    failures += 1
                    detail += " [insufficient lead]"
            else:
                failures += 1
                detail = "not covered; " + "; ".join(f"{e['station_m']:.1f} m: {e['line']}" for e in prior_cues)
            print(f"{route}, {member}, entry {station:.1f} m: {detail}", flush=True)
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
