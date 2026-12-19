#!/usr/bin/env bash
# Synthetic end-to-end run: extract -> lock -> train -> sealed eval -> failures -> export -> Swift parity and latency.
# Synthetic numbers check the pipeline only. They are not BendAhead results.
set -euo pipefail
cd "$(dirname "$0")/.."            # ml/
D=${1:-data/bendahead-smoke}
rm -rf "$D"
python3 -m bendahead.synthetic --order-only --bends-per-city 200 --seed 0 --out "$D/examples" > "$D.extract.log"
python3 -m bendahead.split lock --examples "$D/examples" --lock-path "$D/split_lock.json" > /dev/null
python3 -m bendahead.train --examples "$D/examples" --out "$D/run" --lock-path "$D/split_lock.json" > /dev/null
python3 -m bendahead.evaluate --examples "$D/examples" --run "$D/run" --out "$D/sealed" --unseal \
    --lock-path "$D/split_lock.json" --seal-log "$D/seal_log.jsonl" > /dev/null
python3 -m bendahead.failures --pred "$D/sealed/predictions.jsonl.gz" --out "$D/sealed/failures.md" > /dev/null
python3 -m bendahead.export --run "$D/run" --out "$D/ondevice" > /dev/null
(cd bendahead/swift && swift build -c release --scratch-path "../../$D/swift-build" > /dev/null 2>&1)
"$D/swift-build/release/bendahead-bench" "$D/ondevice/bendahead_ondevice.json" "$D/ondevice/parity_fixture.json" 200 > "$D/ondevice/bench.json"
sed -n '1,12p' "$D/sealed/results.md"
cat "$D/ondevice/bench.json"
