# WS10-c: TIGER state build fan-out

Pipeline commit: `32fb87766f41340f19b70061a1a1f51634007c7c`. Each build runs the unmodified pipeline with `--force --osm-ref --skip-pack`. This is a records handoff, not an RYDU build or evidence that the shipped-warning comparison passed.

## Queue and ownership

| Builder | Assigned states | Status |
| --- | --- | --- |
| Agent 1 Linux VM | NM NV UT ND SD MS NH NE | Agent 1 owns the serial queue. |
| Arav's M1 Pro | TN OH NJ SC | Serial at nice 10, after the RI benchmark. |
| Kaggle CPU | NC OR PA OK MT NY VT WA WI WV WY | Five concurrent batches; launch the remainder as slots free. |

The original partition missed VT, WA, WI, WV and WY; neither upstream record directory held them, so they were added to Kaggle. The other 28 jurisdictions (including DC and the earlier RI output) were reported as upstream-owned and were not replaced by this work.

## State results

Peak RSS comes from the build stats in MiB. Source columns count curves by the actual SQLite provenance; a configured input can contribute geometry without having any retained curves of its own. A dash means pending or unmeasured, not zero.

| State | Builder | Start–end (UTC) | Wall | Peak RSS | Curves | Warnable | Official / OSM / HPMS / TIGER | SQLite / stats / result SHA-256 |
| --- | --- | --- | ---: | ---: | ---: | ---: | --- | --- |
| NC | Kaggle | — | — | — | — | — | — | — |
| OR | Kaggle | — | — | — | — | — | — | — |
| PA | Kaggle | — | — | — | — | — | — | — |
| OK | Kaggle | — | — | — | — | — | — | — |
| MT | Kaggle | — | — | — | — | — | — | — |
| NY | Kaggle | — | — | — | — | — | — | — |
| VT | Kaggle | — | — | — | — | — | — | — |
| WA | Kaggle | — | — | — | — | — | — | — |
| WI | Kaggle | — | — | — | — | — | — | — |
| WV | Kaggle | — | — | — | — | — | — | — |
| WY | Kaggle | — | — | — | — | — | — | — |
| TN | Mac | — | — | — | — | — | — | — |
| OH | Mac | — | — | — | — | — | — | — |
| NJ | Mac | — | — | — | — | — | — | — |
| SC | Mac | — | — | — | — | — | — | — |

### Mac timing slice

RI on the M1 Pro started at 06:57:17 UTC and finished at 06:58:21 UTC, November 30, 2026: 63.58 s elapsed, 830.0 MiB peak RSS, 22,272 curves and 15,154 warnable curves. The pre-existing VM stats put build-only time at 182.3 s; the Mac build-only phase was 43.5 s. The faster Mac run supports keeping its four assigned states, but the previous VM run lacks a pinned environment and is not an identity oracle.

The older VM SQLite and the Mac SQLite differ: 22,277 vs. 22,272 curves and 15,158 vs. 15,154 warnable, respectively. Both have the same input feature counts, 61,835 conflated ways, and 613,998 vertices. Comparing the stored coordinate JSON as a multiset matches 22,235 curves; comparing IDs alone matches 26. IDs encode positional chain and detector indexes, so a change in enumeration changes identifiers even for unchanged geometries. The remaining geometric and warnability differences are not yet explained. This is not a successful same-pipeline cross-machine check.

## Kaggle reproduction

The Kaggle connector could save and run private notebooks but did not expose dataset creation. The approved fallback was to embed a code-only archive in private notebook source and make Internet-enabled CPU notebooks download their public inputs directly. No Git credentials, app data, or drive records were uploaded. Build the exact embedded archive from the Git object:

```bash
ref=32fb87766f41340f19b70061a1a1f51634007c7c
git archive --format=tar.gz "$ref" \
  tools/{build_arkansas,build_curves}.py \
  tools/osm/{build_state,download,states}.py tools/osm/requirements.txt \
  tools/sources/{pipeline,build,adapters,arcgis,fill,hpms,validate}.py \
  data/sources/sources.json > runtime.tar.gz
sha256sum runtime.tar.gz
base64 -w 0 runtime.tar.gz > runtime.b64
```

The archive digest is `8775712a6f5a008038f049ec761345d72342da709bd514c5fb40c1369e86f8a4`. The notebook decodes and verifies it before extracting. From the extracted repository:

```bash
python -m pip install -r tools/osm/requirements.txt
python -m pip freeze
export RYDAR_WS10_WORK=/tmp/ws10c/work
export RYDAR_OSM_WORK=/tmp/ws10c/osm
export OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
python -I tools/sources/pipeline.py "$STATE" --force --osm-ref --skip-pack
```

The wrapper checks for the explicit `<STATE> ok` line: the pipeline catches per-state errors and may otherwise exit zero. The notebook exports the SQLite, stats, result, logs, timing, package versions, Geofabrik input digest and Last-Modified, TIGER input digests and a SHA-256 manifest. Kaggle reported four CPUs, about 31 GiB RAM, and a hard limit of five concurrent CPU batch sessions. The first five notebook versions failed before the pipeline started because the image lacks `/usr/bin/time`; the corrected wrapper measures wall time with Python and preserves the pipeline's own peak RSS measurement.

Notebook slugs use `aravhawk/ws10c-build-<state-lowercase>`; the separate connectivity probe is `aravhawk/ws10c-network-preflight`. Keep them private and keep the build outputs available until the local handoff is verified.

## Acceptance and handoff

For each completed output, compare the SQLite `curves` and `curve_extra` counts with the stats, check that their IDs join one-for-one, reproduce the upstream warning predicate by source, and require the result to include the OSM baseline comparison. Check the TIGER input and per-source provenance, the pinned commit, and all recorded file hashes. After staging in `~/.capy/work/ws10c/records-c/`, transfer accepted records to `~/.capy/work/ws10b/records/` with overwrite disabled and verify the copied hashes. The combining build and 100% identical shipped-warning check are separately owned by agent 1.
