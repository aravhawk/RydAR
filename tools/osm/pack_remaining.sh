#!/bin/sh
# Finish packing: the largest states first, one at a time with every core inside the fit, then the
# rest in parallel. Resumable: make_packs.py skips a state whose pack matches its extract sha256.
cd "$(dirname "$0")/../.." || exit 1
PY=${PYTHON:-python3}
for big in CA TX VA; do
  $PY tools/osm/make_packs.py $big --jobs 1 --workers 4
done
$PY tools/osm/make_packs.py --jobs 4
$PY tools/osm/make_manifest.py
$PY tools/osm/report.py
