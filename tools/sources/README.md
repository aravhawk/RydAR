# Conflated state builds

This pipeline builds evaluation and app-candidate records from state road inventories, federal HPMS, OpenStreetMap, and Census TIGER/Line. The [state catalog](../../docs/data-sources/STATES.md) identifies the candidate inputs, and [data/sources/sources.json](../../data/sources/sources.json) selects the adapters and fallbacks. Treat a full union as evaluation data unless the [source terms and exclusions](../../docs/results/app-licensing.md) clear the selected inputs.

Use Linux x86-64 and Python 3.12 for record builds. The [fan-out ledger](../../docs/results/state-build-fanout.md) specifies the pinned environment, state variants, input checksums, and Kaggle method used to produce the measured artifacts. The sources can change; a run with current downloads is not a byte-for-byte reproduction.

```sh
python3 -m venv .venv
. .venv/bin/activate
pip install -r tools/osm/requirements.txt
export RYDAR_WS10_WORK="$HOME/.capy/work/ws10"
python tools/sources/pipeline.py RI --skip-pack  # evaluation records and validation
python tools/sources/build.py IN --tag app     # an explicitly configured app variant
```

Keep raw downloads and SQLite records out of Git. For the packaged national file, follow the [RYDU build and replay guide](../rydu/README.md). Keep Arkansas on its shipped store; see the [continuity measurements](../../docs/results/arkansas-continuity.md).
