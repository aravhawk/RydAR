#!/usr/bin/env bash
# End-to-end smoke test of the multi-dataset pipeline. Runs on CPU in about 20 minutes
# (faster on an M1 with DEVICE=mps). Every number it prints is a SMOKE-TEST number:
# a small RSCD subset, 5 epochs, and an RTK check. None of it is Arkansas
# accuracy, and none of it says how good a full training run would be.
#
#   bash ml/smoke_test.sh            # uses ml/data and writes ml/runs/smoke
#   DATA=/some/dir OUT=/some/out DEVICE=mps EPOCHS=5 bash ml/smoke_test.sh
set -euo pipefail
cd "$(dirname "$0")/.."
DATA=${DATA:-ml/data}
OUT=${OUT:-ml/runs/smoke}
DEVICE=${DEVICE:-auto}
EPOCHS=${EPOCHS:-5}
PER_CLASS=${PER_CLASS:-200}
PY=${PY:-python3}
mkdir -p "$DATA" "$OUT"
t0=$(date +%s)
stamp() { echo "$1 $(( $(date +%s) - t0 ))s" | tee -a "$OUT/timings.txt"; }
: > "$OUT/timings.txt"

$PY -m unittest discover -s ml/tests -t . 2>&1 | tail -3 | tee "$OUT/unittest.txt"
stamp unit_tests_done

$PY ml/fetch_rscd_subset.py --out "$DATA/rscd" --per-class "$PER_CLASS" --cache "$DATA/rscd-central-directory.bin" > "$OUT/fetch_rscd.json"
if [ ! -d "$DATA/rtk/RTK" ] && [ ! -d "$DATA/rtk/image" ]; then
  mkdir -p "$DATA/rtk"
  curl -sL -o "$DATA/rtk/RTK.zip" 'https://data.mendeley.com/public-files/datasets/hssswvmjwf/files/2c72e75d-1f50-457a-86f0-a5e3a4174df9/file_downloaded'
  echo "78803e8df89eae6130139ee9c48de947edd08015fe56826c30fdacb2599841db  $DATA/rtk/RTK.zip" | sha256sum -c - || shasum -a 256 -c <(echo "78803e8df89eae6130139ee9c48de947edd08015fe56826c30fdacb2599841db  $DATA/rtk/RTK.zip")
  (cd "$DATA/rtk" && unzip -q -o RTK.zip)
fi
stamp data_ready
$PY ml/datasets.py summary rscd="$DATA/rscd" rtk="$DATA/rtk" > "$OUT/data_summary.json"
$PY ml/datasets.py export "$OUT/rtk_heldout.csv" val:0.25 rtk="$DATA/rtk"

train() {  # name aug datasets...
  local name=$1 aug=$2; shift 2
  [ -f "$OUT/$name.pt" ] || $PY ml/train_multi.py "$@" --eval-dataset rtk="$DATA/rtk" --aug "$aug" --epochs "$EPOCHS" --batch 32 --workers 3 \
      --val-fraction 0.25 --device "$DEVICE" --out "$OUT/$name.pt" > "$OUT/$name.log" 2>&1
  $PY ml/eval_arkansas.py --labels "$OUT/rtk_heldout.csv" --checkpoint "$OUT/$name.pt" --device "$DEVICE" \
      --title "SMOKE TEST ($name): RTK held-out frame blocks, NOT an Arkansas result" --out "$OUT/$name.eval" --resamples 1000 > /dev/null
  stamp "$name"_done
}
train r1_rscd_noaug none --dataset rscd="$DATA/rscd"
train r2_rscd_strongaug strong --dataset rscd="$DATA/rscd"
train r3_rscd_rtk_strongaug strong --dataset rscd="$DATA/rscd" --dataset rtk="$DATA/rtk" --sampler dataset_balanced

$PY ml/datasets.py export "$OUT/rtk_all.csv" all rtk="$DATA/rtk"
for name in r1_rscd_noaug r2_rscd_strongaug; do  # these never saw RTK, so all 701 frames are zero-shot
  $PY ml/eval_arkansas.py --labels "$OUT/rtk_all.csv" --checkpoint "$OUT/$name.pt" --device "$DEVICE" \
      --title "SMOKE TEST ($name): all RTK frames, zero-shot, NOT an Arkansas result" --out "$OUT/$name.rtk_all.eval" --resamples 1000 > /dev/null
done
$PY ml/eval_corruptions.py --dataset rscd="$DATA/rscd" --split val:0.25 --limit 600 --device "$DEVICE" \
    --checkpoint "$OUT/r1_rscd_noaug.pt" --checkpoint "$OUT/r2_rscd_strongaug.pt" --out "$OUT/corruptions"
$PY ml/convert_coreml.py "$OUT/r3_rscd_rtk_strongaug.pt" "$OUT/smoke.mlpackage" > "$OUT/coreml_convert.log" 2>&1
$PY ml/check_coreml.py "$OUT/r3_rscd_rtk_strongaug.pt" "$OUT/smoke.mlpackage" 2>/dev/null > "$OUT/coreml_check.json"
stamp coreml_done
echo "Smoke test finished. Outputs in $OUT"
