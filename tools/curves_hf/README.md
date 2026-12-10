# Hosted curve tiles

Run from the repository root on Linux with Python 3 and either Swift 6 or Docker
(`swift:6.0`). The decoder compiles the app's RYDU reader and reuses the site
exporter's NDJSON format. State files use two-digit FIPS names (`44.ndjson` for
RI); both tools map FIPS to USPS codes from `data/county-counts.json`.

```sh
tools/ci/fetch_us_rydu.sh
tools/curves_hf/decode_rydu.sh --rydu ios/RydAR/us.rydu --out ./build/curve-dump
python3 tools/curves_hf/build_tiles.py --dump-dir ./build/curve-dump \
  --out ./build/curve-tiles --verify
python3 tools/curves_hf/measure_viewports.py ./build/curve-tiles
```

Use fresh output directories for builds and decodes. Build scratch files are
placed in the output directory and removed at the end; allow several GB for
both the US NDJSON dump and intermediate rows. `--verify` checks compressed
sizes and hashes, decoded row and curve counts, bounds, ordering, leaf
assignment, and global ID uniqueness. To recheck an existing build, run
`build_tiles.py --out ./build/curve-tiles --verify` without `--dump-dir`.

Nothing is excluded by default (owner decision 2026-12-09: AR and NJ are included although no explicit redistribution grant
was found; see `docs/maintainers/curves-hosting.md`). Pass `--exclude AR,NJ` to leave states out, and
`--arkansas-dir data/arkansas-public-map` to include the legacy Arkansas files (the pinned US RYDU does not contain
Arkansas). A nonempty `--exclude` is applied before the quadtree is built, and `--only` intersects with the result.

Each curve belongs to one adaptive XYZ leaf, selected by its middle vertex;
the manifest stores the full geometry's bounds even when it extends outside
that cell. Rows are sorted by radius then ID. Moving down the quadtree stops
at 20,000 curves or zoom 14 by default (`--max-leaf`, `--max-z`).

To regenerate the checked-in sample:

```sh
tools/curves_hf/decode_rydu.sh --rydu ios/RydAR/us.rydu \
  --states CT,DC,DE,RI --out ./build/curve-sample-dump
python3 tools/curves_hf/build_tiles.py --dump-dir ./build/curve-sample-dump \
  --out ./build/curve-sample --only CT,DC,DE,RI --verify
python3 tools/curves_hf/measure_viewports.py ./build/curve-sample --compare-geojson
```

Replace the checked-in sample's `manifest.json` and `tiles/` with the verified
outputs, keeping the total under 4 MB and leaving `report.json` local. The
report contains size and count percentiles, per-state totals, timings, and
peak RSS. The measurement script estimates a cold viewport: it sums complete
leaves whose data bounds touch each view, not just curves within its bounds.

## Measured cold viewport cost (full build with Arkansas, no exclusions)

North-up MapLibre view (512 CSS px/world tile at each zoom); cells show tiles / curves / compressed MB.

| Centre | Screen | z9 | z10 | z11 | z12 | z13 |
|---|---|---:|---:|---:|---:|---:|
| Los Angeles | Phone (390×844) | 10 / 85,790 / 2.483 | 4 / 26,258 / 0.778 | 2 / 14,674 / 0.437 | 2 / 14,674 / 0.437 | 1 / 11,019 / 0.329 |
| Los Angeles | Desktop (1280×800) | 17 / 142,360 / 4.087 | 6 / 37,833 / 1.123 | 4 / 26,258 / 0.778 | 2 / 14,674 / 0.437 | 1 / 11,019 / 0.329 |
| New York | Phone (390×844) | 8 / 77,599 / 2.429 | 2 / 7,432 / 0.237 | 2 / 7,432 / 0.237 | 2 / 7,432 / 0.237 | 2 / 7,432 / 0.237 |
| New York | Desktop (1280×800) | 13 / 123,239 / 3.911 | 5 / 34,037 / 1.056 | 5 / 34,037 / 1.056 | 2 / 7,432 / 0.237 | 2 / 7,432 / 0.237 |
| Houston | Phone (390×844) | 6 / 46,101 / 1.306 | 2 / 17,248 / 0.486 | 1 / 11,856 / 0.339 | 1 / 11,856 / 0.339 | 1 / 11,856 / 0.339 |
| Houston | Desktop (1280×800) | 8 / 52,898 / 1.489 | 4 / 33,187 / 0.936 | 1 / 11,856 / 0.339 | 1 / 11,856 / 0.339 | 1 / 11,856 / 0.339 |
| Denver | Phone (390×844) | 9 / 67,345 / 2.101 | 5 / 39,877 / 1.247 | 2 / 16,352 / 0.507 | 1 / 8,039 / 0.242 | 1 / 8,039 / 0.242 |
| Denver | Desktop (1280×800) | 12 / 90,457 / 2.802 | 7 / 46,240 / 1.445 | 4 / 25,282 / 0.784 | 1 / 8,039 / 0.242 | 1 / 8,039 / 0.242 |
| Atlanta | Phone (390×844) | 6 / 75,481 / 2.452 | 4 / 54,413 / 1.773 | 4 / 54,413 / 1.773 | 4 / 54,413 / 1.773 | 4 / 54,413 / 1.773 |
| Atlanta | Desktop (1280×800) | 14 / 126,504 / 4.035 | 6 / 64,936 / 2.106 | 4 / 54,413 / 1.773 | 4 / 54,413 / 1.773 | 4 / 54,413 / 1.773 |
| Providence | Phone (390×844) | 4 / 31,571 / 0.982 | 3 / 29,051 / 0.908 | 1 / 16,940 / 0.540 | 1 / 16,940 / 0.540 | 1 / 16,940 / 0.540 |
| Providence | Desktop (1280×800) | 10 / 93,698 / 2.834 | 3 / 46,012 / 1.408 | 1 / 16,940 / 0.540 | 1 / 16,940 / 0.540 | 1 / 16,940 / 0.540 |
| Rural Montana | Phone (390×844) | 2 / 8,458 / 0.261 | 2 / 8,458 / 0.261 | 2 / 8,458 / 0.261 | 1 / 5,421 / 0.172 | 1 / 5,421 / 0.172 |
| Rural Montana | Desktop (1280×800) | 3 / 25,179 / 0.742 | 3 / 25,179 / 0.742 | 2 / 8,458 / 0.261 | 1 / 5,421 / 0.172 | 1 / 5,421 / 0.172 |
| Rural Nevada | Phone (390×844) | 4 / 39,013 / 1.032 | 1 / 11,256 / 0.306 | 1 / 11,256 / 0.306 | 1 / 11,256 / 0.306 | 1 / 11,256 / 0.306 |
| Rural Nevada | Desktop (1280×800) | 4 / 39,013 / 1.032 | 2 / 18,617 / 0.500 | 2 / 18,617 / 0.500 | 1 / 11,256 / 0.306 | 1 / 11,256 / 0.306 |
