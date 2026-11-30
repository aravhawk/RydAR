# WS10-c: TIGER state build fan-out

Pipeline commit: `32fb87766f41340f19b70061a1a1f51634007c7c`. Each build runs the unmodified pipeline with `--force --osm-ref --skip-pack`. This is a records handoff, not an RYDU build or evidence that the shipped-warning comparison passed.

## Queue and ownership

| Builder | Assigned states | Status |
| --- | --- | --- |
| Agent 1 Linux VM | NM NV UT ND SD MS NH NE | Agent 1 owns the serial queue. |
| Arav's M1 Pro | RI comparison only | Native Mac output failed the identity check; the production queue stopped before it wrote a complete record. |
| Additional 16 GB Linux VM | TN OH NJ SC | Serial after a byte-identical RI probe. |
| Kaggle CPU | NC OR PA OK MT NY VT WA WI WV WY | Five concurrent batches; production builds use the pinned Linux runtime. |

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
| TN | Additional Linux VM | 07:12:35.800–07:35:17.715 | 1,361.9 s | 3,966.7 | 522,032 | 382,013 | 0 / 93,040 / 315,906 / 113,086 | `eed3dd250084b5819d372970463ae428cc58edfd7d6daba6635006dcf4581db9` / `02024efcbbd8a7cdb0cf354165cc9690a6b18363796503f8e8fc96f9ee922dfd` / `97bacd1aff61c162f55b912e9083b2dc943ec08412e36e2f41c1213fb626bddd` |
| OH | Additional Linux VM | — | — | — | — | — | — | — |
| NJ | Additional Linux VM | — | — | — | — | — | — | — |
| SC | Additional Linux VM | — | — | — | — | — | — | — |

### Mac timing slice

RI on the M1 Pro started at 06:57:17 UTC and finished at 06:58:21 UTC, November 30, 2026: 63.58 s elapsed, 830.0 MiB peak RSS, 22,272 curves and 15,154 warnable curves. The earlier VM stats put build-only time at 182.3 s; the Mac build-only phase was 43.5 s. Despite the speedup, the Mac is not a production builder because RI did not match the Linux output.

The VM's same-commit rerun reproduced its older SQLite byte for byte (`f5a3c4e1c11631edfb55a2f42fb91b5fe393b0f22e7204f28374cd4c8eaf915e`). The Mac SQLite (`251dc467e3f901b596aca010f923d1f78b48540a6877d9057f67febddfc8e48c`) differs: 22,277 vs. 22,272 curves and 15,158 vs. 15,154 warnable, respectively. Both downloaded the same 52,588,157-byte OSM snapshot (`66480800d9916263891f821ee1e12e6dd11d5890a552f39a176e385d897fc318`, Last-Modified November 30 at 00:12:39 GMT), used TIGER 2025, and reported the same input feature counts, 61,835 conflated ways and 613,998 vertices.

The seven direct Python dependencies had the same versions, but the Mac ran arm64 CPython 3.12.13 and NumPy built with Accelerate; the VM ran x86_64 CPython 3.12.3. The stored coordinate JSON, turn direction and provenance match for 22,235 curves, but 21,519 of those have differing floating-point radii, and 22,209 have differing IDs. IDs encode positional chain and detector indexes, so changes in enumeration can change them even for unchanged geometries. These checks localize the difference to the native build path rather than a different OSM snapshot, but they do not isolate the native library or precise operation that changed curve membership. The Mac artifacts were kept only as comparison evidence; TN, OH, NJ and SC moved to the pinned Linux queue.

### Linux identity probe

The additional Linux VM ran RI from 07:09:57.619 to 07:12:32.653 UTC on November 30, a 155.02 s wall time and 680.0 MiB peak RSS. Its SQLite matched agent 1's byte for byte: 22,277 curves, 22,277 provenance rows, 15,158 warnable curves, and the same upstream OSM digest. The additional Linux VM ran Ubuntu 24.04, x86_64 CPython 3.12.3, SQLite 3.45.1, GEOS 3.14.1, PROJ 9.8.1 and GDAL 3.12.4.

The pinned Kaggle RI ran 07:36:14.245–07:39:28.348 UTC (194.10 s, 693.9 MiB). It used the same OSM input and matched the VM on all curve IDs, coordinate geometry, provenance rows and all 15,158 warnable IDs. It differs in only two SQLite values: 106 rows have a different radius and 4,833 rows have a different deflection, with a maximum absolute difference of `1.706e-13`. The venv used the same Python and GIS library versions, but the NumPy wheel dispatched up to X86_V3 in Kaggle and up to X86_V4/AVX-512 on the additional VM. This is consistent with the observed floating-point roundoff. Kaggle SQLite SHA-256: `c22a4f8b351c3b8d22b639910ae5fee74060169328736aac72f08b6d7ccae2d6`. This diagnostic is not a tolerance in the final warning replay.

The archived agent 1 TN SQLite also matched the pinned additional Linux VM's TN byte for byte. The archived stats lacked peak RSS, so the new record and both metadata files were transferred with overwrite disabled after the older files were moved aside. The transferred SHA-256s match the TN row above.

The comparison applies to SQLite records. The stats and result files include execution timestamps and timing measurements, so they are checked for schema and counts and hashed separately for transport rather than held to a byte-equality requirement across runs.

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
python -m pip install --target /tmp/ws10c/bootstrap uv==0.13.4
uv=/tmp/ws10c/bootstrap/bin/uv
"$uv" venv --managed-python --python 3.12.3 /tmp/ws10c/venv
py=/tmp/ws10c/venv/bin/python
"$uv" pip install --python "$py" \
  geopandas==1.2.0 numpy==2.5.5 pandas==3.1.1 pyogrio==0.13.0 \
  pyproj==3.8.0 requests==2.34.2 shapely==2.2.0
"$uv" pip freeze --python "$py"
export RYDAR_WS10_WORK=/tmp/ws10c/work
export RYDAR_OSM_WORK=/tmp/ws10c/osm
export OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
"$py" -I tools/sources/pipeline.py "$STATE" --force --osm-ref --skip-pack
```

The wrapper checks for the explicit `<STATE> ok` line: the pipeline catches per-state errors and may otherwise exit zero. The notebook exports the SQLite, stats, result, logs, timing, package versions, Geofabrik input digest and Last-Modified, TIGER input digests and a SHA-256 manifest. Kaggle reported four CPUs, about 31 GiB RAM, and a hard limit of five concurrent CPU batch sessions. The first five notebook versions failed before the pipeline started because the image lacks `/usr/bin/time`; the corrected wrapper measures wall time with Python and preserves the pipeline's own peak RSS measurement.

Notebook slugs use `aravhawk/ws10c-build-<state-lowercase>`; the separate connectivity probe is `aravhawk/ws10c-network-preflight`. Pinned PA and NY share the PA notebook, and pinned WA and VT share the WA notebook. Each worker has its own virtual environment, work directory and archive, so the two states can run concurrently without sharing interim source artifacts. Keep the notebooks private and keep their build outputs available until the local handoff is verified.

The unpinned Pennsylvania run failed after the FHWA and OSM steps: Census returned a 247-byte HTML response with HTTP 200 for Crawford County's 2025 TIGER archive. The pinned retry pre-stages the verified official ZIP at `$RYDAR_WS10_WORK/sources/tiger/PA/tl_2025_42039_roads.zip`, so the unchanged adapter reads it. A fresh URL query fetched the full 2,164,697-byte ZIP; its SHA-256 is `2db82fc520e2815ea48b1e9b3d28dbaceb2fb5cbc99670dfaac7a7a36c96efde`. The retry uses the same county and vintage; no layer or feature is omitted.

## Acceptance and handoff

For each completed output, compare the SQLite `curves` and `curve_extra` counts with the stats, check that their IDs join one-for-one, reproduce the upstream warning predicate by source, and require the result to include the OSM baseline comparison. Check the TIGER input and per-source provenance, the pinned commit, and all recorded file hashes. After staging in `~/.capy/work/ws10c/records-c/`, transfer accepted records to `~/.capy/work/ws10b/records/` with overwrite disabled and verify the copied hashes. The combining build and 100% identical shipped-warning check are separately owned by agent 1.
