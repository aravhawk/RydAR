# Hosted curve geometry

RydAR hosts the full warnable-curve geometry for included states as compact gzip tiles on a public
Hugging Face dataset. The site requests tiles for the current map viewport instead of bundling the whole
country into a Netlify deploy. The dataset card records sources and licences.

## Run a release

1. Hark adds the repository Actions secret `HF_TOKEN`: use a fine-grained Hugging Face token with write access
   for the account that will own the public dataset. Do not pass the token as a workflow input or command-line argument.
2. In GitHub, open **Actions → Publish curves to Hugging Face → Run workflow**. Keep `dry_run` checked for the first
   run. The workflow downloads the pinned RYDU, verifies and measures the tiles, and saves the report and manifest as
   an Actions artifact. It does not contact Hugging Face.
3. Review the counts, tile sizes and the licence gate below. Then rerun with the same inputs
   and `dry_run=false`. The default dataset name is `rydar-curves`, under the token owner's account (`aravhawk/rydar-curves`).

## Licence gate

Federal HPMS and Census TIGER/Line are public domain; the OpenStreetMap-derived database carries ODbL 1.0 and
attribution. The [state source table](../../tools/curves_hf/sources.json) records the official layers as well.

**Historical owner decision (2026-12-09):** the hosted build included Arkansas and New Jersey. That choice was not a license grant. NJGIN's current [road terms](https://www.nj.gov/njgin/edata/roads/) expressly allow redistribution of derived content with source acknowledgement. Arkansas still has no explicit grant, and mixed Colorado derivatives require ShareAlike review. To omit a state in a future separate build, use the publisher's `exclude_states` input; do not republish existing assets as part of a documentation change.

| State | Official source | Redistribution grant | Default |
|---|---|---|---|
| AK | Alaska DOT&PF | Yes; credit required | In |
| AR | Arkansas GIS Office, Arkansas Centerline File | **No licence stated** (catalog) | In, owner decision |
| CO | Colorado DOT | CC BY-SA 4.0; share-alike differs from ODbL, legal review advised | In |
| DC | DDOT via DC GIS / Open Data DC | CC BY 4.0 | In |
| IA | Iowa DOT | CC BY 4.0 and Iowa DOT GIS Terms of Use | In |
| KY | Kentucky Transportation Cabinet | CC0 | In |
| MA | MassDOT | Public domain | In |
| MS | MDOT via MARIS | Public domain; credit requested | In |
| NJ | NJ Office of Information Technology, Office of GIS | Derived-content redistribution with source acknowledgement ([NJGIN terms](https://www.nj.gov/njgin/edata/roads/)) | In |
| SD | South Dakota DOT | Yes; cite source and mark modifications | In |
| UT | Utah Geospatial Resource Center | CC BY 4.0 | In |

NJ is a separate gate from the [app licence review](../results/app-licensing.md): the
[national provenance counts](../results/national-provenance.md) show 122,891 official NJ records in the app build.
CC BY-SA 4.0 and ODbL are distinct share-alike licences; get legal review before relying on the mixed dataset.

## Running it

Hark's first run: **`dry_run` checked, `exclude_states` blank.** Read the run summary (the table should show
`States excluded: none`, 51 jurisdictions and about 10.49M curves). The publishing run uses the same inputs with
`dry_run` unchecked.

## Serving limits and rollback

Hark reported 3,000 anonymous file requests per five minutes per IP and verified CORS and HTTP Range support
on dataset file URLs; these were not re-verified here. Keep the dataset to a few thousand files, with at most
a few hundred in each directory. The uploader batches tile commits and commits the card, manifest and stale-tile
removals together after the tile uploads.

If a publish should be rolled back, use `git revert` in the Hugging Face dataset repo. Revert **all** commits
in that publish (the tile batches as well as the last commit), starting at the latest commit and working back to
the previous revision recorded in the workflow log. Push the rollback together so there is no intermediate
public manifest.
If the dataset or its manifest disappears, the site falls back to the bundled 50 sharpest curves per county.
To disable hosted tiles at the site, set the hosted-curves base URL constant to an empty string.

## Site behaviour

The loader builds from `web/browser/` into `web/public/curves-hf/`. The one place to point it at the dataset is `CURVES_BASE_URL` in
`web/browser/config.mts` (set to `https://huggingface.co/datasets/aravhawk/rydar-curves/resolve/main/`; change the
owner if the Hugging Face account is different, or set it to `""` to switch hosted tiles off). If the manifest or tiles
cannot be fetched (404, 429, blocked network, bad JSON), the page keeps drawing the bundled 50 sharpest curves per county
exactly as before. A missing dataset (404) or a broken manifest is asked about once per page load; a rate limit or network error backs off 30 s, 60 s, up
to 10 min. No Netlify header or meta tag sets a Content-Security-Policy, so no
`connect-src` change is needed; if one is added later it must allow `https://huggingface.co` and the redirect hosts
`https://*.hf.co` (CDN and xet bridge). Tiles are fetched and gunzipped in a Web Worker, so the main thread never parses
them; at most 24 tiles on desktop (12 on phones, 8 with Save-Data) are requested per view.

To preview before the dataset exists, open the site with `?curves=/data/curves-hf-sample/` (a same-origin path to the
checked-in CT, DC, DE and RI sample) or `?curves=off` to force the bundled fallback.

## What the page counts

The published 6,810,279 comes from the older OpenStreetMap-only state packs (`data/county-counts.json`). The curves
in `us_exact.rydu` come from a different, multi-source build (HPMS, TIGER and OpenStreetMap conflated), so for the same
counties it holds more curves: 10,339,070 for 49 states and DC, against 6,656,970 published for the same geography.
The two cannot be matched curve by curve. So that the map labels exactly what it draws, once the manifest loads the
page replaces the county, state and total counts with `manifest.counties` (the number of curves in the tiles, per county)
and says so on the page; states left out of the dataset keep their published count and the 50 sharpest curves. Before
the manifest loads, or if it cannot, the page keeps the static headline until the outcome is known, then prints the
bundled 6,810,279 with its own label ("county counts; the map draws the 50 sharpest in each county").

Every other count on the site (the map page headline before scripts run, meta descriptions, JSON-LD, `llms.txt`, the
app store draft) comes from `web/content/curve-totals.json`, written from the published manifest by
`python3 tools/curves_hf/export_totals.py` and checked by `pnpm run build` (`check-seo`) and `pnpm test`. After a
publish, run the script, commit the file with the rebuilt assets (`pnpm run build`), and use `--check` to confirm the
committed file still equals the live manifest. The copy says "curves in the dataset", never "every curve".

## Measured size

Full build, Arkansas legacy included and nothing excluded, on the pinned `us_exact.rydu` (Linux, 1 CPU):

| Measurement | Value |
|---|---:|
| Curves | 10,492,379 (10,339,070 RYDU + 153,309 Arkansas) |
| Tiles (gzip files) | 1,245 |
| Total gzip size | 305.76 MB |
| Tile size p50 / p95 / max | 216 / 513 / 644 KB |
| Curves per tile p50 / p95 / max | 7,552 / 17,307 / 19,973 |
| Manifest | 141.9 KB |
| Decode / build / verify | 116 s / 662 s / 85 s, peak 40 MiB |

If `AR,NJ` were excluded instead (153,309 Arkansas and 91,988 New Jersey curves): 1,213 tiles, 10,247,082 curves,
297.8 MB. The compact delta format is 62% smaller than gzipped GeoJSON for the same tiles (30.9 against 81.9 bytes per
curve). A phone-sized or desktop view of a large metro needs 1 to 17 tiles and 0.2 to 4 MB; the full table is in
`tools/curves_hf/README.md`.
