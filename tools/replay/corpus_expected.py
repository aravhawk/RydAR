#!/usr/bin/env python3
"""Build or verify the clean, constant-pace simulator GPX expectation manifest."""

import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

from corpus_replay import OUTLINE_AR, SQLITE_AR, read_rows, write_rows
from corpus_smoke import make_drive


PACE = {"speed_mps": 10, "interval_s": 1, "horizontal_accuracy_m": 5, "speed_accuracy_mps": 1,
        "clock": "zero-based clean replay fix times, not simulator callback timestamps"}


def sidecar(gpx, manifest):
    row = manifest["routes"].get(gpx.stem)
    if row is None or row["gpx_sha256"] != sha256(gpx.read_bytes()).hexdigest():
        raise ValueError(f"No matching clean warning expectations for {gpx.name}")
    return {key: value for key, value in manifest.items() if key != "routes"} | {"id": gpx.stem} | row


def events(drive, run):
    if run["id"] != drive["id"] or len(run["fixes"]) != len(drive["fixes"]):
        raise ValueError(f"Replay stream is not aligned with {drive['id']}")
    result = []
    for index, (fix, row) in enumerate(zip(drive["fixes"], run["fixes"], strict=True)):
        if fix["t"] != row["t"]:
            raise ValueError(f"Replay fix-time mismatch for {drive['id']} at {index}")
        if row["spoken"] is None:
            continue
        speed = re.search(r"\b(\d+) mph\b", row["spoken"])
        result.append({"fix_index": index, "time_s": row["t"], "input_speed_mps": fix["speed"],
                       "advisory_speed_mph": int(speed[1]) if speed else None, "station_m": fix["s_m"],
                       "line": row["spoken"], "curve_ids": [member["id"] for member in row["warned"]]})
    return result


def observe(args, arm, path, drives):
    source, output = (path / name for name in ("input.jsonl", "output.jsonl"))
    write_rows(source, drives)
    command = [str(args.replay.resolve()), "corpus", "--arm", arm, "--input", str(source), "--out", str(output),
               "--scratch", str(path), "--arkansas-legacy", str(SQLITE_AR), "--arkansas-outline", str(OUTLINE_AR)]
    if arm != "launch":
        command += ["--old", str(args.sqlite), "--rydu", str(args.rydu)]
    subprocess.run(command, check=True, timeout=300, env={**os.environ, "SWIFT_DETERMINISTIC_HASHING": "1"})
    return [events(drive, run) for drive, run in zip(drives, read_rows(output), strict=True)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--gpx-dir", required=True, type=Path)
    parser.add_argument("--replay", required=True, type=Path)
    parser.add_argument("--engine-ref", help="immutable engine revision used for the reference")
    parser.add_argument("--sqlite", type=Path)
    parser.add_argument("--rydu", type=Path)
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--out", type=Path, help="write a new reference manifest")
    action.add_argument("--verify-launch", type=Path, help="verify the stored launch arm without national data")
    args = parser.parse_args()
    if args.out and not (args.engine_ref and args.sqlite and args.rydu):
        parser.error("generation requires --engine-ref, --sqlite and --rydu")
    paths = sorted(args.gpx_dir.glob("*.gpx"))
    if not paths:
        parser.error("no GPX files to replay")
    drives = [make_drive(path, False, PACE["speed_mps"]) | {"id": path.stem} for path in paths]
    with tempfile.TemporaryDirectory(prefix="corpus-expect-") as tmp:
        launch = observe(args, "launch", Path(tmp), drives)
        if args.verify_launch:
            manifest = json.loads(args.verify_launch.read_text())
            if {p.stem for p in paths} != manifest["routes"].keys() or manifest["playback"] != PACE:
                parser.error("exported routes or playback settings differ from the checked-in expectations")
            for path, drive, observed in zip(paths, drives, launch, strict=True):
                pinned = sidecar(path, manifest)
                if len(drive["fixes"]) != pinned["fix_count"] or observed != pinned["expected"]["launch"]:
                    parser.error(f"clean launch expectations changed for {path.stem}")
            print(f"Verified {len(paths)} launch sidecars: {sum(map(len, launch))} clean warnings")
            return
        national = observe(args, "new", Path(tmp), drives)
        if national != observe(args, "old", Path(tmp), drives):
            parser.error("clean national warning output differs between SQLite and RYDU")
    manifest = {"schema_version": 1, "engine_ref": args.engine_ref, "playback": PACE, "routes": {}}
    for path, drive, local, usa in zip(paths, drives, launch, national, strict=True):
        manifest["routes"][drive["id"]] = {"gpx_sha256": sha256(path.read_bytes()).hexdigest(),
                                          "fix_count": len(drive["fixes"]),
                                          "expected": {"launch": local, "national": usa}}
    args.out.write_text(json.dumps(manifest, separators=(",", ":"), sort_keys=True) + "\n")
    print(f"{len(paths)} routes, {sum(len(d['fixes']) for d in drives)} fixes, "
          f"{sum(map(len, launch))} launch and {sum(map(len, national))} national warnings")


if __name__ == "__main__":
    main()
