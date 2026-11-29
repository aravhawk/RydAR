#!/bin/bash
# Reproduces docs/results/ws12-personalization.{md,json}. About 5 minutes on 2 cores. Needs Swift 6.x on PATH.
# Usage: tools/replay/run_ws12.sh [work_dir]
set -euo pipefail
cd "$(dirname "$0")/../.."
W="${1:-$HOME/.capy/work/ws12}"
mkdir -p "$W"
(cd tools/replay && swift build -c release --product replay --scratch-path "$W/build")
"$W/build/release/replay" personalize --old ios/RydAR/curves.sqlite --trips 30 --scratch "$W/scratch" --out "$W/raw.json" fixtures/haden-rd.gpx fixtures/old-wire-approach.gpx
(cd tools/osm/swiftcheck && swift test --scratch-path "$W/build-check" 2>&1 | tee "$W/swiftcheck-all.log" | grep -E "error|failed|PROPERTY|Executed")
python3 tools/replay/assemble_ws12.py "$W/raw.json" "$W/swiftcheck-all.log" docs/results "$W/mutations.json"
