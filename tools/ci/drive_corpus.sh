#!/usr/bin/env bash
set -euo pipefail

root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
cd "$root"
work=${1:-$(mktemp -d)}
mkdir -p "$work"
PYTHONPATH="$root/tools" python3 -m pytest -q tools/tests/test_corpus_faults.py
python3 tools/replay/corpus_smoke.py "$work/drives.jsonl" fixtures/haden-rd.gpx fixtures/old-wire-approach.gpx
bash tools/replay/run_corpus.sh "$work" "$work/drives.jsonl" --launch-only --jobs 2 \
  --report-only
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
assert not any(finding["kind"] == "higher_speed" and finding["curve"] == "007-517-1495"
               for finding in jitter["violations"]), "Haden jitter raised the advisory already in force for 007-517-1495"
PY
