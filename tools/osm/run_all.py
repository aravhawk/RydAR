#!/usr/bin/env python3
"""Resumable driver: build the OSM curve records for many states, one state per subprocess.

  python3 tools/osm/run_all.py                    # all 50 states + DC, smallest extract first
  python3 tools/osm/run_all.py AR OK TX           # a subset
  python3 tools/osm/run_all.py --force AR         # rebuild even if a finished stats file exists

A state counts as done when WORK/records/<ST>.stats.json exists and its extract_sha256 matches
the downloaded extract. Each state is a separate process so memory is released between states;
peak resident memory and wall time of every child are recorded in WORK/records/run_log.jsonl.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import download  # noqa: E402
import states  # noqa: E402

WORK = download.WORK
RECORDS = WORK / "records"


def done(code: str) -> bool:
    stats = RECORDS / f"{code}.stats.json"
    info = (WORK / "pbf" / f"{states.slug(code)}-latest.osm.json")
    if not (stats.exists() and info.exists() and (RECORDS / f"{code}.sqlite").exists()):
        return False
    return json.loads(stats.read_text()).get("extract_sha256") == json.loads(info.read_text()).get("sha256")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("states", nargs="*")
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--no-download", action="store_true", help="skip states whose extract is not already downloaded")
    args = parser.parse_args()
    codes = [c.upper() for c in args.states] or list(states.STATES)
    RECORDS.mkdir(parents=True, exist_ok=True)
    download.download_boundaries()
    sizes = {}
    for code in list(codes):
        info = WORK / "pbf" / f"{states.slug(code)}-latest.osm.json"
        if args.no_download and not info.exists():
            codes.remove(code)
            continue
        sizes[code] = download.download_state(code).stat().st_size
    for code in sorted(codes, key=sizes.get):
        if done(code) and not args.force:
            print(f"{code}: already built", flush=True)
            continue
        started = time.time()
        child = subprocess.Popen([sys.executable, str(Path(__file__).with_name("build_state.py")), code],
                                 stdout=open(RECORDS / f"{code}.log", "w"), stderr=subprocess.STDOUT)
        _, status, usage = os.wait4(child.pid, 0)
        entry = {
            "state": code, "exit": os.waitstatus_to_exitcode(status), "wall_s": round(time.time() - started, 1),
            "peak_rss_mb": round(usage.ru_maxrss / 1024), "extract_bytes": sizes[code],
        }
        with open(RECORDS / "run_log.jsonl", "a") as log:
            log.write(json.dumps(entry) + "\n")
        print(json.dumps(entry), flush=True)
        stats = RECORDS / f"{code}.stats.json"
        if entry["exit"] == 0 and stats.exists():
            data = json.loads(stats.read_text())
            data["peak_rss_mb"] = entry["peak_rss_mb"]
            stats.write_text(json.dumps(data, indent=1))


if __name__ == "__main__":
    main()
