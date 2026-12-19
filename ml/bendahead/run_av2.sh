#!/usr/bin/env bash
# The BendAhead run on Argoverse 2 on one machine. The recorded run used the staged GitHub workflow
# (.github/workflows/bendahead-av2.yml); see README.md. Each step stops if the previous one failed.
#
#   ml/bendahead/run_av2.sh /path/to/av2/motion-forecasting
#
# Download first (train and val only; tens of GB; check the size on argoverse.org):
#   s5cmd --no-sign-request cp "s3://argoverse/datasets/av2/motion-forecasting/train/*" /path/to/av2/motion-forecasting/train/
#   s5cmd --no-sign-request cp "s3://argoverse/datasets/av2/motion-forecasting/val/*"   /path/to/av2/motion-forecasting/val/
# Python 3.12 with pyarrow (only the extract step reads parquet). Everything else is standard library.
set -euo pipefail
AV2=${1:?path to av2/motion-forecasting}
cd "$(dirname "$0")/.."   # ml/
EX=data/bendahead/examples
RUN=runs/bendahead
WORKERS=${WORKERS:-8}

# 1. Extract bend passes. Sealed cities are written to $EX/sealed and never read until step 4.
python -m bendahead.extract --av2-root "$AV2" --out "$EX" --workers "$WORKERS"

# 2. Lock the split once. Commit ml/bendahead/split_lock.json before training.
[ -f bendahead/split_lock.json ] || python -m bendahead.split lock --examples "$EX"
python -m bendahead.split verify --examples "$EX"

# 3. Train on the four train cities (seeds 0, 1, 2 from split_manifest.json) and tune the fixed rules.
python -m bendahead.train --examples "$EX" --out "$RUN"

# 4. The sealed evaluation (Pittsburgh, Washington, D.C.). Appends to bendahead/seal_log.jsonl; commit it.
python -m bendahead.evaluate --examples "$EX" --run "$RUN" --out "$RUN/sealed" --unseal

# 5. Failure analysis on the sealed predictions.
python -m bendahead.failures --pred "$RUN/sealed/predictions.jsonl.gz" --out "$RUN/sealed/failures.md"

# 6. Research-build export and the Swift parity and latency check on this machine.
python -m bendahead.export --run "$RUN" --out "$RUN/ondevice"
(cd bendahead/swift && swift build -c release)
bendahead/swift/.build/release/bendahead-bench "$RUN/ondevice/bendahead_ondevice.json" "$RUN/ondevice/parity_fixture.json" 2000 \
    | tee "$RUN/ondevice/bench.json"
