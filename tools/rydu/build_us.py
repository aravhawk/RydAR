#!/usr/bin/env python3
"""One command: per-state records -> us.rydu (the whole-US offline file).

  python3 tools/rydu/build_us.py --records ~/.capy/work/ws3/records --work ~/.capy/work/ws11/us --out us.rydu
  python3 tools/rydu/build_us.py --records R --work W --out ca_tx.rydu --states CA TX      # a subset
  python3 tools/rydu/build_us.py ... --block 64 --no-verify

Steps (each is skipped when its output is newer than its input, so a rerun after one state changed only re-exports that state):
  1. export   tools/rydu/export_records.py   records/<ST>.sqlite -> work/export/<ST>.tsv    (Python, one process per state)
  2. build    the Swift builder tools/replay/Sources/RydUBuild (needs a Swift 5.9+ toolchain: Linux or macOS)
  3. verify   the builder decodes every block it wrote and compares each curve with the export (the build fails on any difference)

The packed file is the lossless re-encoding of the exports: the polyline is exact, the radius is the same uint16 x 0.01 ft the RYDC
packs use, ids, names, county, surface and deflection are exact. See docs/OFFLINE_US.md.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
import export_records  # noqa: E402


def export_one(args):
    records, out = args
    if out.exists() and out.stat().st_mtime >= records.stat().st_mtime:
        return records.stem, None
    tmp = out.with_suffix(".tmp")
    stats = export_records.export(records, tmp)
    tmp.rename(out)
    return records.stem, stats


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--records", required=True, type=Path, help="directory of <ST>.sqlite per-state records (tools/osm output)")
    parser.add_argument("--work", required=True, type=Path, help="scratch directory for the exports (about 1.5 GB for the US)")
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--states", nargs="*", help="state codes (default: every <ST>.sqlite in --records that has a .stats.json)")
    parser.add_argument("--coverage", type=Path, default=ROOT / "data" / "state-manifest.json", help="manifest whose state outlines become the coverage section")
    parser.add_argument("--block", type=int, default=64)
    parser.add_argument("--jobs", type=int, default=os.cpu_count() or 1)
    parser.add_argument("--builder", type=Path, help="prebuilt rydu-build binary (default: swift build in tools/replay)")
    parser.add_argument("--no-verify", action="store_true")
    parser.add_argument("--exact-radius", action="store_true", help="store every radius as the exact double of the records (about 6.7 bytes more per curve); default stores the 0.01 ft code that keeps every spoken output")
    args = parser.parse_args()

    states = sorted(s.upper() for s in args.states) if args.states else sorted(
        p.stem for p in args.records.glob("??.sqlite") if (args.records / f"{p.stem}.stats.json").exists())
    if not states:
        sys.exit("no per-state records found")
    export_dir = args.work / "export"
    export_dir.mkdir(parents=True, exist_ok=True)
    for stale in export_dir.glob("*.tsv"):
        if stale.stem not in states:
            stale.unlink()
    started = time.time()
    with ProcessPoolExecutor(args.jobs) as pool:
        for code, stats in pool.map(export_one, [(args.records / f"{s}.sqlite", export_dir / f"{s}.tsv") for s in states]):
            print(f"export {code}: {'up to date' if stats is None else json.dumps(stats)}", flush=True)
    print(f"exported {len(states)} states in {time.time() - started:.0f} s")

    builder = args.builder
    if builder is None:
        subprocess.run(["swift", "build", "-c", "release", "--product", "rydu-build"], cwd=ROOT / "tools" / "replay", check=True)
        shown = subprocess.run(["swift", "build", "-c", "release", "--product", "rydu-build", "--show-bin-path"],
                               cwd=ROOT / "tools" / "replay", check=True, capture_output=True, text=True).stdout.strip()
        builder = Path(shown) / "rydu-build"
    command = [str(builder), "build", "--export", str(export_dir), "--out", str(args.out), "--block", str(args.block),
               "--stats", str(args.out) + ".stats.json"]
    if args.coverage.exists():
        command += ["--coverage", str(args.coverage)]
    if args.exact_radius:
        command.append("--exact-radius")
    if not args.no_verify:
        command.append("--verify")
    subprocess.run(command, check=True)
    print(f"{args.out}: {args.out.stat().st_size:,} bytes")


if __name__ == "__main__":
    main()
