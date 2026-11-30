# WS10-c: TIGER state build fan-out

Pipeline commit: `32fb87766f41340f19b70061a1a1f51634007c7c`. Each build runs the unmodified pipeline with `--force --osm-ref --skip-pack`. This is a records handoff, not an RYDU build or evidence that the shipped-warning comparison passed.

Model: GPT 6.2 Sol (medium) for both the coordinator and the additional Linux builder.

All 15 WS10-c record sets were verified and transferred without overwrite by 10:14:12 UTC on November 30, 2026. The last two transfers, MT and NC, closed the two gaps in the parent's independently checked 49-jurisdiction inventory. The combined input now covers all 50 states and DC; the combined build and exact shipped-warning replay are still separate work.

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
| NC | Kaggle | 08:16:42.508–09:53:45.768 | 5,823.3 s | 5,504.8 | 636,658 | 435,035 | 0 / 244,353 / 262,079 / 130,226 | `f773e2a21263392bdf667d399d342f2ae33f7e7d77d0aaecd4b0a7d1a54f9d46` / `afe5eb79647d4805b1380ee2abc4224211e9af06be84778e81e825f8a25180f3` / `30d1a0b201aa7d56d0e20d8c7b63cdf82cbaee1d9346367704ff04cd528cab0d` |
| OR | Kaggle | 08:08:04.602–08:54:45.182 | 2,800.6 s | 5,585.0 | 1,233,876 | 597,319 | 0 / 649,352 / 45,547 / 538,977 | `1cda88e2ad060252a5d216df95c6147e40e5783e3962f0742ff8dde41328d622` / `dcad177f5774b7ad7526e9240e5965b4049960f0335963fdb420f7581be9a22f` / `c02d740b9bfbb60b61d2b9a033cc9e15d5985a722cae2f40a3b103479b015fbd` |
| PA | Kaggle | 08:16:28.236–09:02:53.321 | 2,785.1 s | 5,846.1 | 553,212 | 332,653 | 0 / 178,176 / 204,175 / 170,861 | `7adbc35d0f235d114fc2445c76b0f01e203872e7fe37f1851d9666ad135322fa` / `e218095cfd9669caf5215053518750084660cf44e05a0cfc539bcbdcda465a7a` / `23b11692deb3a0e45be9d6a053db1cf630554da4dbe21a931d30eddd90cbb565` |
| OK | Additional Linux VM | 08:05:44.939–08:39:34.601 | 2,029.7 s | 3,408.7 | 342,269 | 121,593 | 0 / 174,105 / 16,136 / 152,028 | `8e4b104e27bc8217645fb41c38859c16ebbce7efbb96853d12f6d9e9525a7b1a` / `ec8519e89832e72e52eede29b151d0f09175a1d77fbfa901c6c9ed5530f7d387` / `23f34fd4c5ace5e706124fde115589dc0f9d9017d14827b2ee7b0d5649dd303c` |
| MT | Kaggle | 08:28:35.469–09:59:54.775 | 5,479.3 s | 3,218.6 | 638,612 | 308,188 | 142,368 / 273,609 / 0 / 222,635 | `3d9232d0e6dd0dcf7c1993e765ad5d98313790e28efa4006fcaf7c55ae41236a` / `c8fd97476366d9719335ab040cd663df3a84c19c86b08f755146e680aeac4c81` / `df8ac893ae5d2c6157b651d7b7f7c1fa25efbfcd0d9d1d0097688a84a9d26a24` |
| NY | Kaggle | 07:37:59.447–08:07:06.028 | 1,746.6 s | 5,116.9 | 355,129 | 159,894 | 0 / 127,001 / 159,916 / 68,212 | `b87961803195833f9cd871eef316b43abef110dce138b725293ba03877670e48` / `e7f67a878a6d1f4f0528da3c7f7976af984a462a8e54872acd54e78f480b63ff` / `43f65d1f53130e1b7139b456c7906b617991fc5b0c1523d59a004a838637aa79` |
| VT | Kaggle | 07:44:16.715–07:48:21.859 | 245.1 s | 867.9 | 89,190 | 58,562 | 42,147 / 31,394 / 0 / 15,649 | `af879a9b1809c666c019f323ce8509fd12bc9403b8a4d9d4291ed4d89bd3d0a6` / `1b46545155c18acca38b839136815030ff87dcb2da4d5d794a801dcc20fd3c92` / `967708568a522141e7d5da440d35956962b9ae1dc437bbb6b0095d41e00ea72e` |
| WA | Kaggle | 07:44:16.721–08:14:22.544 | 1,805.8 s | 3,967.8 | 752,658 | 354,933 | 0 / 490,533 / 38,343 / 223,782 | `57244f7b2465266364f0c9958b9459ea109f7887452b0eb74e02444133d7c70c` / `37aa0e33148e5a5817f2f14dfc65589db66634d04e0233cf1beb8f5b6b87002e` / `c5f879745cf91c754decc4a45556249f4ecbaab27ce7ee6f2f05d612293ee95b` |
| WI | Kaggle | 08:08:04.596–08:26:06.219 | 1,081.6 s | 2,777.4 | 287,853 | 111,696 | 147,003 / 84,765 / 0 / 56,085 | `173fcdcfccd439604924bde3ee1b52279a039929ea1a295a7e8edbca11abc684` / `ecd47164057f3cc9e230a261995611229f0804b5c9c9551cb33156a3d9fc6a30` / `7b80dbaec329233eb8e2327371f305a18271fd0f76a5de75d2894a4c54c1fe0f` |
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

VT was the third pinned cross-machine state. The additional Linux VM ran 08:39:41.605–08:42:04.791 UTC (143.2 s, 852.5 MiB in the builder stats). Its 46,319,564-byte OSM input and all 14 TIGER ZIPs matched Kaggle by SHA-256, as did all 89,190 curve IDs, coordinate geometries and provenance rows and all 58,562 warnable IDs. The only row differences are radii (366 rows, max `1.706e-13`) and deflections (18,809 rows, max `1.422e-13`). Its SQLite SHA-256 is `5af617910d24e98883111b275d219afb94cdd148428e347991f9945c51dadeee`; Kaggle supplies the production file shown in the table. The additional VM shut down its work after this comparison, after preserving the requested artifacts and cleaning its raw source files.

The pinned Linux Oklahoma and the earlier unpinned Kaggle Oklahoma match on every curve ID, coordinate geometry and provenance row, with exactly the same 121,593 warnable IDs. They used the same Geofabrik digest (`cb5b28cee6dd4d9f1b3053bcb877712c78772f0db630aee42399cc00314924d6`). Only radii (2,068 rows) and deflections (64,031 rows) differ, at most `2.274e-13` in either field. The unpinned artifact (`242237eac69ce96c54f31b63635b43d52e0e1938ca514eba712e82c9cad31f0f`) remains comparison-only; the handoff uses the pinned Linux records.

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
root="/tmp/ws10c/$STATE"
python -m pip install --target "$root/bootstrap" uv==0.13.4
uv="$root/bootstrap/bin/uv"
"$uv" venv --managed-python --python 3.12.3 "$root/venv"
py="$root/venv/bin/python"
"$uv" pip install --python "$py" \
  geopandas==1.2.0 numpy==2.5.5 pandas==3.1.1 pyogrio==0.13.0 \
  pyproj==3.8.0 requests==2.34.2 shapely==2.2.0
"$uv" pip freeze --python "$py"
export RYDAR_WS10_WORK="$root/work"
export RYDAR_OSM_WORK="$root/osm"
export OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
"$py" -I tools/sources/pipeline.py "$STATE" --force --osm-ref --skip-pack
```

The wrapper checks for the explicit `<STATE> ok` line: the pipeline catches per-state errors and may otherwise exit zero. The notebook exports the SQLite, stats, result, logs, timing, package versions, Geofabrik input digest and Last-Modified, TIGER input digests and a SHA-256 manifest. Kaggle reported four CPUs, about 31 GiB RAM, and a hard limit of five concurrent CPU batch sessions. The first five notebook versions failed before the pipeline started because the image lacks `/usr/bin/time`; the corrected wrapper measures wall time with Python and preserves the pipeline's own peak RSS measurement.

The private notebooks under `aravhawk` are `ws10c-build-mt`, `ws10c-build-nc`, `ws10c-build-ok`, `ws10c-build-or`, `ws10c-build-pa`, `ws10c-build-ri`, `ws10c-build-wa`, `ws10c-build-wv`, `ws10c-pinned-mt`, and `ws10c-network-preflight`. Pinned pairs share the PA (PA/NY), WA (WA/VT), WV (WV/WY), and OR (OR/WI) notebooks. Each worker has its own virtual environment, work directory and archive, so the two states can run concurrently without sharing interim source artifacts. Keep the notebooks private and keep their build outputs available until the local handoff is verified.

The unpinned Pennsylvania run failed after the FHWA and OSM steps: Census returned a 247-byte HTML response with HTTP 200 for Crawford County's 2025 TIGER archive. The pinned retry pre-stages the verified official ZIP at `$RYDAR_WS10_WORK/sources/tiger/PA/tl_2025_42039_roads.zip`, so the unchanged adapter reads it. A fresh URL query fetched the full 2,164,697-byte ZIP; its SHA-256 is `2db82fc520e2815ea48b1e9b3d28dbaceb2fb5cbc99670dfaac7a7a36c96efde`. The retry uses the same county and vintage; no layer or feature is omitted.

Oregon's initial job and Pennsylvania's first pinned retry also hit repeated ArcGIS HPMS pagination errors. The two official HPMS endpoints reported the same full-state totals: Oregon 576,259 features, Pennsylvania 1,042,201. The diagnosed retries called the pinned commit's `hpms.download_socrata(state)` and verified those exact totals before writing a cache completion marker identifying the Socrata source and preserving both endpoint counts. The successful builds kept the OSM baseline and all 36 Oregon and 67 Pennsylvania TIGER county ZIPs; the Pennsylvania manifest contains the verified Crawford ZIP digest.

To reproduce the fallback, run this from the extracted repository with the same environment as above before invoking the pipeline. Use the current, independently checked ArcGIS full-state count as `expected`. The preseed step itself is included in the notebook's wall time.

```bash
"$py" -I - "$STATE" "$expected" <<'PY'
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path.cwd() / "tools/sources"))
import hpms

state, expected = sys.argv[1], int(sys.argv[2])
summary = hpms.download_socrata(state)
assert summary["features"] == expected and summary["layer"] == hpms.SOCRATA
record = {
    **summary, "state": state, "ingestion": "pinned pipeline federal Socrata fallback",
    "arcgis_observed_feature_count": expected, "arcgis_primary_layer": hpms.LAYER,
}
payload = json.dumps(record, indent=2) + "\n"
(hpms.folder(state) / "DONE").write_text(payload)
print(payload, end="")
PY
```

The earlier Oklahoma notebook completed in 2,075 s, North Carolina in 4,177 s, and Montana in 6,135 s. Their base images used CPython 3.13, NumPy 2.1.3 and Pandas 2.3.3, so their artifacts and verified manifests were retained as comparisons only. Production Oklahoma moved to the additional pinned Linux VM; North Carolina and Montana were rebuilt with the pinned Kaggle environment. The final two manifests include all 100 North Carolina and 56 Montana TIGER county ZIPs.

## Estimate and actuals

The first estimate for pinned NC was 09:25 UTC based on its earlier 70-minute run; it finished at 09:53:46 UTC after 97m03s. MT was estimated to finish at 10:10 UTC based on its earlier 102-minute run; it finished at 09:59:55 UTC after 91m19s and was the last production build to finish. The 15 verified WS10-c record sets contain 7,003,908 curves, of which 3,766,167 meet the pipeline's warnable predicate. No runs needed spatial tiling.

## Acceptance and handoff

For each completed output, compare the SQLite `curves` and `curve_extra` counts with the stats, check that their IDs join one-for-one, reproduce the upstream warning predicate by source, and require the result to include the OSM baseline comparison. Check the TIGER input and per-source provenance, the pinned commit, and all recorded file hashes. After staging in `~/.capy/work/ws10c/records-c/`, transfer accepted records to `~/.capy/work/ws10b/records/` with overwrite disabled and verify the copied hashes. The combining build and 100% identical shipped-warning check are separately owned by agent 1.

## License-clean APP variants

All seven assigned variants were transferred without overwrite by 11:10:38 UTC, with all 14 destination SHA-256s matching. They contain 2,994,574 curves and 1,682,908 warnable curves. MT (16m01s) and NC (33m21s) both beat the 85-minute estimates; PA was the last APP job to finish, at 11:00:25 UTC.

The tagged build uses commit `3762cdcb750e0f488774515ca280e391bdb6d970` and the same pinned x86_64 Linux runtime and Python packages. These states use only FHWA HPMS, OpenStreetMap and Census TIGER; the other statewide sources do not have a stated redistribution grant. The full union remains a separate evaluation dataset. The SQLite `curves` and `curve_extra` counts, per-source counts, exact warnable counts and both output hashes were checked before handoff. Each accepted stats file declares redistribution allowed and only public-domain and ODbL source licenses.

```bash
RYDAR_WS10_WORK="$WORK" RYDAR_OSM_WORK="$OSM_WORK" \
  "$VENV/bin/python" -I tools/sources/build.py "$STATE" --tag app
```

Kaggle used the same code-only archive command with the APP commit, SHA-256 `0ac982745eaebd8e554a6a9eaef8f8f4fefff1d61a85f394c453c271f89da66c`. The private jobs started MT, NC, PA, OH and VT in that order. The additional pinned Linux VM ran WI then WV. APP notebook slugs under `aravhawk`: `ws10c-app-mt`, `ws10c-app-nc`, `ws10c-app-pa`, `ws10c-app-oh`, `ws10c-app-vt`. The output pair retains the `-app` suffix in the VM's `records/` directory.

The PA build pre-staged the full 1,042,201-feature Socrata HPMS cache and the verified Crawford TIGER ZIP after the earlier evaluation runs identified both source failures. WI switched to the pinned Socrata fallback after ArcGIS POST timeouts and verified the same 902,611-feature count on both providers. WV used native ArcGIS with all 332,630 features, matching the independently checked Socrata count.

| State | Builder | Start–finish (UTC) | Wall | Peak RSS (MiB) | Curves | Warnable | HPMS / OSM / TIGER | SQLite / stats SHA-256 |
| --- | --- | --- | ---: | ---: | ---: | ---: | --- | --- |
| MT | Kaggle | 10:22:21.317–10:38:22.445 | 961.1 s | 2,433.0 | 630,562 | 235,118 | 19,982 / 346,816 / 263,764 | `7ba315c11bce6b657d6c6cd72f87d8e359f3144ec05cdcd989695edbd19e58b1` / `067c4f47ffd27ae970f4ff650760890309be8e905bc462cfe064a3d5ebc36cd8` |
| NC | Kaggle | 10:22:22.002–10:55:42.527 | 2,000.5 s | 5,386.2 | 636,693 | 434,949 | 262,026 / 244,401 / 130,266 | `454693bb6978b4e805a936b297afa2fadc6d950216638d94730bea716da377ba` / `4418a861ca748d3fdf4bca840605a817be0b5bc7e880495cd3c74f403830ec8b` |
| PA | Kaggle | 10:22:26.541–11:00:25.423 | 2,278.9 s | 5,893.6 | 553,426 | 332,681 | 204,306 / 178,238 / 170,882 | `ddecd5a0b6e6eaa19a7500002aa882b3d96da192530809ca3a2c9cd237626490` / `d2d4c4dd60d96c8aaa69169f66f088a17c12a6b3d5bc0af02b3afaf23de771fb` |
| OH | Kaggle | 10:22:25.483–10:49:16.595 | 1,611.1 s | 3,829.2 | 350,082 | 236,807 | 232,048 / 43,551 / 74,483 | `d3e1c82480fe56c9543b2ce04d7047bd5020e00594f198f54b64abe372e4b366` / `18ae0f0ffbcb61f2bb5f48a8d0c7c14743b21dda027e565ab2abd31501f9d3b8` |
| VT | Kaggle | 10:22:30.749–10:28:18.969 | 348.2 s | 976.6 | 86,502 | 55,197 | 30,495 / 38,841 / 17,166 | `8faf047dc4bdbb708a1fd3ebd2a31ac49752c290380b366ea301d4419159fc8f` / `57f218fed1635b63a00c73356931efad6625a67a5f4edec1973850227895bd3c` |
| WI | Additional Linux VM | 10:23:03–10:43:25 | 1,222 s | 3,764.2 | 296,509 | 120,435 | 18,742 / 208,288 / 69,479 | `000593cd50c6eee00c4970121ef69a6132b8076eff29e008d6c30f55acdc5573` / `f403f189b38d6265d5d327c9482431815403ee6caa4260b2b07d482649afa9e9` |
| WV | Additional Linux VM | 10:43:46–10:51:32 | 466 s | 3,539.9 | 440,800 | 267,721 | 147,570 / 90,594 / 202,636 | `e3cf7f48e093f7b55167f8c5a9261c333aef11d0eab8d1dbcd2280e0718ecc58` / `e83553c4c23673ce8796ea4dfaa9e8c64a3570d1561e5f0613f177dcc28f4ca6` |

### Additional APP variants: IN, LA, AZ, MI

The follow-up used the same pinned commit, runtime and verification. After the earlier VM's ArcGIS pagination failures, the IN, LA and AZ jobs pre-staged Socrata HPMS data and checked it against the ArcGIS full-state counts: IN 530,981, LA 391,787, AZ 487,034. MI used native ArcGIS. The additional private Kaggle slugs are `aravhawk/ws10c-app-in`, `aravhawk/ws10c-app-la`, `aravhawk/ws10c-app-az` and `aravhawk/ws10c-app-mi`.

| State | Builder | Start–finish (UTC) | Wall | Peak RSS (MiB) | Curves | Warnable | HPMS / OSM / TIGER | SQLite / stats SHA-256 |
| --- | --- | --- | ---: | ---: | ---: | ---: | --- | --- |
| IN | Kaggle | 11:11:56.131–11:35:17.728 | 1,401.6 s | 3,358.6 | 221,607 | 112,814 | 13,199 / 131,617 / 76,791 | `0172ef2f0c2dc47aee1c34eca616c468c34b06db125f45430b35b9e6e8bb3e75` / `f2b98e36db433f58634eb02d1ffce332ac91ae9b99792150074cf4580d87aa9f` |
| LA | Kaggle | 11:11:58.128–11:32:34.524 | 1,236.4 s | 2,905.5 | 211,657 | 126,069 | 98,486 / 68,365 / 44,806 | `141692d6aacc0af4a2767650c4ed2aecd56be468e62567322d2ef9bda7fc68b6` / `0f928b694803777b3b95d5da39ac346417feed70addd82178d8506aa671c306e` |
| AZ | Kaggle | 11:12:00.611–11:39:26.613 | 1,646.0 s | 4,489.9 | 628,788 | 247,753 | 51,507 / 375,227 / 202,054 | `789348674a1b344de030972d052115d5f6ef85fbe259714319e018df26205659` / `06fe5084c0a7db4311dfd664aba5c5e16aecfaabe54690acc9222943f15bcdff` |
| MI | Kaggle | 11:12:00.902–11:35:44.025 | 1,423.1 s | 3,237.4 | 423,754 | 151,844 | 9,822 / 322,069 / 91,863 | `7be32ae3a2109fb8562418be8d1c49220f83e481883fd527b861926e43528431` / `249464311c895b4f883fd3831e0e8be026227a38b9bb12a6bafe4eabeda82a34` |
