# WS10-c: TIGER state build fan-out

Pipeline commit: `32fb87766f41340f19b70061a1a1f51634007c7c`. Each build runs the unmodified pipeline with `--force --osm-ref --skip-pack`. This is a records handoff, not an RYDU build or evidence that the shipped-warning comparison passed.

## Queue and ownership

| Builder | Assigned states | Status |
| --- | --- | --- |
| Agent 1 Linux VM | NM NV UT ND SD MS NH NE | Agent 1 owns the serial queue. |
| Arav's M1 Pro | RI comparison only | Native Mac output failed the identity check; the production queue stopped before it wrote a complete record. |
| Additional 16 GB Linux VM | TN OH NJ SC OK | Serial after a byte-identical RI probe. |
| Kaggle CPU | NC OR PA MT NY VT WA WI WV WY | Five concurrent batches; production builds use the pinned Linux runtime. |

The original partition missed VT, WA, WI, WV and WY; neither upstream record directory held them, so they were added to Kaggle. The other 28 jurisdictions (including DC and the earlier RI output) were reported as upstream-owned and were not replaced by this work.

## State results

Peak RSS comes from the build stats in MiB. Source columns count curves by the actual SQLite provenance; a configured input can contribute geometry without having any retained curves of its own. A dash means pending or unmeasured, not zero.

| State | Builder | Start–end (UTC) | Wall | Peak RSS | Curves | Warnable | Official / OSM / HPMS / TIGER | SQLite / stats / result SHA-256 |
| --- | --- | --- | ---: | ---: | ---: | ---: | --- | --- |
| NC | Kaggle | — | — | — | — | — | — | — |
| OR | Kaggle | — | — | — | — | — | — | — |
| PA | Kaggle | — | — | — | — | — | — | — |
| OK | Additional Linux VM | — | — | — | — | — | — | — |
| MT | Kaggle | — | — | — | — | — | — | — |
| NY | Kaggle | 07:37:59.447–08:07:06.028 | 1,746.6 s | 5,116.9 | 355,129 | 159,894 | 0 / 127,001 / 159,916 / 68,212 | `b87961803195833f9cd871eef316b43abef110dce138b725293ba03877670e48` / `e7f67a878a6d1f4f0528da3c7f7976af984a462a8e54872acd54e78f480b63ff` / `43f65d1f53130e1b7139b456c7906b617991fc5b0c1523d59a004a838637aa79` |
| VT | Kaggle | 07:44:16.715–07:48:21.859 | 245.1 s | 867.9 | 89,190 | 58,562 | 42,147 / 31,394 / 0 / 15,649 | `af879a9b1809c666c019f323ce8509fd12bc9403b8a4d9d4291ed4d89bd3d0a6` / `1b46545155c18acca38b839136815030ff87dcb2da4d5d794a801dcc20fd3c92` / `967708568a522141e7d5da440d35956962b9ae1dc437bbb6b0095d41e00ea72e` |
| WA | Kaggle | 07:44:16.721–08:14:22.544 | 1,805.8 s | 3,967.8 | 752,658 | 354,933 | 0 / 490,533 / 38,343 / 223,782 | `57244f7b2465266364f0c9958b9459ea109f7887452b0eb74e02444133d7c70c` / `37aa0e33148e5a5817f2f14dfc65589db66634d04e0233cf1beb8f5b6b87002e` / `c5f879745cf91c754decc4a45556249f4ecbaab27ce7ee6f2f05d612293ee95b` |
| WI | Kaggle | — | — | — | — | — | — | — |
| WV | Kaggle | 08:06:53.703–08:26:31.746 | 1,178.0 s | 3,555.4 | 440,984 | 267,923 | 0 / 90,587 / 147,782 / 202,615 | `7e6efe93267410641eca6a81c060998dd8b9c19965287749089907292f26e319` / `9575506c83e85da9189bcc53bf7665ff604e5143e825450c531f96a6010c7708` / `98a3e33153f81c61614f6dcd0412c2d4bf190a4cb108dae7c09413641ea7a02d` |
| WY | Kaggle | 08:06:53.705–08:18:42.941 | 709.2 s | 1,949.7 | 384,135 | 113,336 | 0 / 263,308 / 25,607 / 95,220 | `dcb961e72740df264ff0cefbe7ebf64c667ead29fbf66c57f968ddab09fe0116` / `e993a6568ae577a81496f1eb025dfe027be2671ff47c65c28696c0fc060ae618` / `541f351817cf3613044f33f1c70cc2cd5827cd0f305209b8490f4d360f24a34f` |
| TN | Additional Linux VM | 07:12:35.800–07:35:17.715 | 1,361.9 s | 3,966.7 | 522,032 | 382,013 | 0 / 93,040 / 315,906 / 113,086 | `eed3dd250084b5819d372970463ae428cc58edfd7d6daba6635006dcf4581db9` / `02024efcbbd8a7cdb0cf354165cc9690a6b18363796503f8e8fc96f9ee922dfd` / `97bacd1aff61c162f55b912e9083b2dc943ec08412e36e2f41c1213fb626bddd` |
| OH | Additional Linux VM | 07:35:21.078–07:46:22.738 | 661.7 s | 3,150.3 | 355,013 | 273,945 | 249,082 / 35,891 / 0 / 70,040 | `dbb5961fd86ddde5c2b6f76b6fb802101574de72972502f7ca57d4e9ac53e11e` / `e18bea22a5cfd27ea4e108726c6ea0c257b4be24ca8c7b7c1e04550ff23dca1b` / `06eef03ca4b2279105bda4c9dbc7114981d9225a34e78f71741160b19d267f4a` |
| NJ | Additional Linux VM | 07:46:30.302–07:55:06.343 | 516.0 s | 1,995.3 | 143,891 | 91,988 | 122,891 / 12,999 / 0 / 8,001 | `54d85749b76dfa6b1fc2984a26bcf7a646a53c30bf13c90b805179566eeb8753` / `1f0a4bc7c86d407b40e2bdc2a31fc3586c1fac0425f35cb906002592935399a8` / `092bf21ea77ba3ddb3445a9bc9fce5d4d4e55a7aedd63db932535eab41ab5279` |
| SC | Additional Linux VM | 07:55:07.509–08:05:38.499 | 631.0 s | 2,833.7 | 268,396 | 157,089 | 0 / 80,621 / 139,757 / 48,018 | `47913a739c3ee2de85db968a37f3f7e5ee8789b476e38d225f876db5cb233c77` / `88c5bec6c3765b2f5148988adb1fe671c86dfea804fe9f6e7de7119b5d747def` / `eb9180b1fb619525673e9cee91c5505215fb98511d039d20a0c1e58943174ec0` |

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

The private notebooks under `aravhawk` are `ws10c-build-mt`, `ws10c-build-nc`, `ws10c-build-ok`, `ws10c-build-or`, `ws10c-build-pa`, `ws10c-build-ri`, `ws10c-build-wa`, `ws10c-build-wv`, `ws10c-pinned-mt`, and `ws10c-network-preflight`. Pinned pairs share the PA (PA/NY), WA (WA/VT), WV (WV/WY), and OR (OR/WI) notebooks. Each worker has its own virtual environment, work directory and archive, so the two states can run concurrently without sharing interim source artifacts. Keep the notebooks private and keep their build outputs available until the local handoff is verified.

The unpinned Pennsylvania run failed after the FHWA and OSM steps: Census returned a 247-byte HTML response with HTTP 200 for Crawford County's 2025 TIGER archive. The pinned retry pre-stages the verified official ZIP at `$RYDAR_WS10_WORK/sources/tiger/PA/tl_2025_42039_roads.zip`, so the unchanged adapter reads it. A fresh URL query fetched the full 2,164,697-byte ZIP; its SHA-256 is `2db82fc520e2815ea48b1e9b3d28dbaceb2fb5cbc99670dfaac7a7a36c96efde`. The retry uses the same county and vintage; no layer or feature is omitted.

Oregon's initial job and Pennsylvania's first pinned retry also hit repeated ArcGIS HPMS pagination errors. The two official HPMS endpoints reported the same full-state totals: Oregon 576,259 features, Pennsylvania 1,042,201. The diagnosed retries call the pinned commit's `hpms.download_socrata(state)` and require the exact total before writing a cache completion marker identifying the Socrata source and preserving both endpoint counts. The unchanged pipeline reads that cache, records Socrata in its source provenance, and still builds the OSM baseline and TIGER layers.

The earlier Oklahoma notebook completed in 2,075 s with 342,269 curves and the earlier North Carolina notebook completed in 4,177 s with 636,658 curves. Both base images used CPython 3.13, NumPy 2.1.3 and Pandas 2.3.3. Their artifacts and verified manifests were retained under comparisons only. Production Oklahoma moved to the additional pinned Linux VM; production North Carolina runs in the pinned Kaggle environment.

## Acceptance and handoff

For each completed output, compare the SQLite `curves` and `curve_extra` counts with the stats, check that their IDs join one-for-one, reproduce the upstream warning predicate by source, and require the result to include the OSM baseline comparison. Check the TIGER input and per-source provenance, the pinned commit, and all recorded file hashes. After staging in `~/.capy/work/ws10c/records-c/`, transfer accepted records to `~/.capy/work/ws10b/records/` with overwrite disabled and verify the copied hashes. The combining build and 100% identical shipped-warning check are separately owned by agent 1.
