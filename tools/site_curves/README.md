# Curve lines on the website map

The homepage map shows a count for every county (`web/public/data/us-counties.geojson`, from `web/content/stats.json`) and,
from zoom 8, the **50 sharpest curves in each county** as lines (`web/public/data/curves/<ST>.json.gz`, one file per state
and DC, 157,136 curves, 12.5 MB in all). The full set is 10.5 million curves and does not fit Netlify; it is tiled for Hugging Face instead (`tools/curves_hf/README.md`,
`docs/maintainers/curves-hosting.md`) and these state chunks are the fallback. Measurements: `docs/maintainers/site-curve-data.md`.

Each chunk is a gzip-compressed GeoJSON FeatureCollection of LineStrings (coordinates rounded to 5 decimals) with
`id, county (5-digit FIPS), radius_ft, deflection_deg, surface, road`. The page decompresses it in the browser
(`DecompressionStream`), so it works with or without `Content-Encoding` headers.

| Step | Script |
|---|---|
| Decode `us_exact.rydu` (release `data-us-exact-v1`) and rank the sharpest 50 per county, all states except Arkansas | `rydu_export/` (`decode.sh`, `dump-extension.swift`, `main.swift`, `prepare.py`, `topk.py`, `web_topk.py`; needs Swift 6, written for GPT 6.2 Sol's measurement run) |
| Arkansas, from the legacy public map files | `make_arkansas_chunk.mjs` |
| Clear the surface label where the data has none (every state but Arkansas) | `blank_unknown_surface.mjs` |

Rank is the smallest `radius_ft` in the county, ties by `id`. Ranking is on the app's warnable-curve records, a larger
definition than the public count (`stats.json`), so a county's lines can include bends the count leaves out.
