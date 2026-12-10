# Website curve data: what ships and what does not

The nationwide data is `us_exact.rydu` (197,717,693 bytes, 10,339,070 curves, release `data-us-exact-v1`; Arkansas stays on
its legacy store). It was decoded with the app's own codec (Swift 6.0.3) and written out in web formats. Sizes, measured by
GPT 6.2 Sol (full tables: Capy Drive `handoffs/rydu-web-sizes.md`):

| Set | Curves | Raw GeoJSON | gzip GeoJSON | PMTiles |
|---|---:|---:|---:|---:|
| Every curve (incl. 153k Arkansas legacy) | 10.49M | 4.93 GB | 760 MB | not built |
| Radius up to 150 ft | 5.25M | 2.47 GB | 380 MB | 765 MB |
| Radius up to 100 ft | 2.84M | 1.32 GB | 204 MB | 470 MB |
| **Sharpest 50 per county (shipped)** | 157,136 | 71 MB | 12.5 MB | 38 MB (K=50) |

Why only the 50 sharpest per county ship: Netlify's free plan meters bandwidth and production deploys in credits (see
`netlify-credits.md`), and every deploy would carry the data. GitHub release assets, where the full file lives, redirect to
signed URLs without CORS headers, so a browser cannot range-read them. Serving the full set needs a host that is not part
of today's setup (object storage or GitHub Pages) and Arav's approval.

Update (ARA-144): the full geometry is also built as small gzip tiles for a public Hugging Face dataset and loaded by the
site when it exists; the 50 per county bundle stays as the fallback. See `curves-hosting.md` and `tools/curves_hf/README.md`.

Licensing: federal HPMS and Census TIGER/Line are public domain; OpenStreetMap is ODbL, so the map shows
"© OpenStreetMap contributors (ODbL)" and the curve extract is an ODbL-covered derived database. The per-state provenance
and the source decisions are in `docs/results/app-licensing.md` and `docs/results/national-provenance.md`; state layers
without a redistribution grant are not in the app's file and so not in this extract.

How the chunks are made: `tools/site_curves/README.md`.
