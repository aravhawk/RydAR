#!/usr/bin/env bash
set -euo pipefail

root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
cd "$root"
work=${1:-$(mktemp -d)}
mkdir -p "$work"
PYTHONPATH="$root/tools" python3 -m pytest -q tools/tests/test_corpus_faults.py
python3 tools/replay/corpus_smoke.py "$work/drives.jsonl" fixtures/haden-rd.gpx fixtures/old-wire-approach.gpx
PYTHONPATH="$root/tools/replay" python3 - "$work/drives.jsonl" <<'PY'
from contextlib import closing
from pathlib import Path
import sys
from xml.etree import ElementTree as ET

from corpus_replay import SQLITE_AR, read_rows, write_rows
from corpus_routes import Centerline, connect, curve_spans

path = Path(sys.argv[1])
drives = list(read_rows(path))
with closing(connect(SQLITE_AR)) as db:
    spans = {}
    for drive in drives:
        fixture, direction, _ = drive["id"].rsplit("-", 2)
        key = fixture, direction
        if key not in spans:
            points = [(float(p.attrib["lon"]), float(p.attrib["lat"]))
                      for p in ET.parse(f"fixtures/{fixture}.gpx").iter() if p.tag.split("}")[-1] == "wpt"]
            line = Centerline(points[::-1] if direction == "reverse" else points)
            projected, _ = curve_spans(line, db)
            scale = drive["km"] * 1000 / line.length
            spans[key] = {curve: [{field: station * scale for field, station in visit.items()}
                                  for visit in visits] for curve, visits in projected.items()}
        drive["curve_spans"] = spans[key]
write_rows(path, drives)
PY
bash tools/replay/run_corpus.sh "$work" "$work/drives.jsonl" --launch-only --jobs 2 \
  --launch-fault-gate --report-only
python3 tools/ci/check_drive_corpus_faults.py "$work/results.json"
python3 tools/replay/corpus_routes.py --gpx-only --out "$work/simulator"
python3 tools/replay/corpus_expected.py --gpx-dir "$work/simulator/gpx" \
  --replay "$work/candidate-build/release/replay" \
  --verify-launch tools/replay/corpus_expected_warnings.json
python3 - "$work/results.json" <<'PY'
import json
import sys

with open(sys.argv[1]) as file:
    report = json.load(file)
assert report["zero_diff"] and report["compared_drives"]["baseline_launch"] == 8
assert report["warnings"] > 0, "fixture became vacuous"
assert report["fault_runs"] == report["fault_runs_injected"] == 152
haden = next(drive for drive in report["drive_results"] if drive["id"] == "haden-rd-reverse-15")
jitter = next(fault for fault in haden["faults"] if fault["name"] == "gps_jitter_15m")
assert jitter["injected"], "Haden jitter regression became vacuous"
assert "007-517-1495" not in jitter["higher_than_clean_members"], "Haden jitter raised the advisory already in force for 007-517-1495"
for arm in ("clean", "fault"):
    evidence = report[f"{arm}_measurements"]
    assert evidence["coverage_opportunities"] and evidence["group_members_route_checked"], "missing route truth"
    assert evidence["standalone_advisory_checks"], "missing standalone advisory observations"
PY
