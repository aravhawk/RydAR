#!/bin/bash
# Reproduces docs/results/ws1-compact-format.{md,json} from scratch. About 90 minutes on 4 cores
# (three full pack builds of about 10 minutes each, then replays and error measurement).
# Needs Swift 6.x on PATH, sqlite3, gzip/xz, and numpy for measure_error.py (PY=/path/to/python if
# the default python3 has none).
# Usage: tools/replay/run_all.sh [work_dir]
set -euo pipefail
cd "$(dirname "$0")/../.."
W="${1:-$HOME/.capy/work/ws1}"
mkdir -p "$W"
S=ios/RydAR/curves.sqlite
R="$W/build/release/replay"
(cd tools/replay && swift build -c release --scratch-path "$W/build")
[ -f "$W/samples.tsv" ] || "$R" sample --old $S --seed 1 --count 3000 --out "$W/samples.tsv"
for TOL in 0.25 0.5 1.0; do
  P="$W/full_tol$TOL.rydc"
  [ -f "$P" ] || python3 tools/compact/build_from_sqlite.py $S "$P" --tol $TOL > "$W/build_tol$TOL.json"
  ${PY:-python3} tools/compact/measure_error.py $S "$P" --out "$W/error_tol$TOL.json" > /dev/null
  "$R" gpx   --old $S --compact "$P" --out "$W/gpx_tol$TOL.json" fixtures/*.gpx
  "$R" synth --old $S --compact "$P" --samples "$W/samples.tsv" --count 1000 --seed 1 --out "$W/synth_tol$TOL.json"
  "$R" synth --old $S --compact "$P" --samples "$W/samples.tsv" --count 1000 --seed 2 --jitter 3 --out "$W/synth_jitter3_tol$TOL.json"
done
"$R" bench --store old --path $S --samples "$W/samples.tsv" --out "$W/bench_old.json"
for TOL in 0.5 1.0; do
  "$R" bench --store compact --path "$W/full_tol$TOL.rydc" --samples "$W/samples.tsv" --out "$W/bench_compact_tol$TOL.json"
done
for f in $S "$W"/full_tol*.rydc; do
  echo "$f raw $(stat -c %s "$f") gzip9 $(gzip -9 -c "$f" | wc -c) xz9 $(xz -9 -c "$f" | wc -c)"
done > "$W/sizes.txt"
python3 tools/replay/assemble_results.py "$W"
# XCTest file on Linux (needs the files above):
(cd tools/replay && RYDAR_CURVES_SQLITE="$PWD/../../$S" RYDAR_CURVES_RYDC="$W/full_tol1.0.rydc" swift test --scratch-path "$W/build-test")
