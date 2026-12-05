# Nationwide RydAR: multi-state coverage, packs, and hosting

RydAR ships Arkansas road data inside the app (Arkansas GIS Office centerlines, `ios/RydAR/curves.sqlite`).
Every other state is an **on-demand state pack**: a RYDC v1 file (`tools/compact/README.md`) built from
OpenStreetMap by `tools/osm`. The app reads a pack with `CompactCurveStore` exactly like the bundled data,
so trips, the map, search, and passes use the same code. Measured sizes are in `docs/results/nationwide-osm.md`.

## The flag

| | |
|---|---|
| UserDefaults key | `rydar.multiStateCoverage` |
| Shipped default | `MultiStateFlag.defaultEnabled` in `ios/RydAR/MultiStateCoverage.swift` (**one constant**; `false`: the launch is Arkansas only until a pack host exists) |
| Override | any stored value wins: a launch argument `-rydar.multiStateCoverage YES`, a debug setting, a test |

**Off** is the original app, byte for byte in behavior: `BundledCurveStore.open()` returns the bundled store itself, the
trip gate is the Arkansas county outline, and the copy says Arkansas.

**On:**
- the trip gate (Home readiness, the "outside" state while driving) is Arkansas plus the outline of every installed pack
  (`AppCoverage.current()`); the 2 km start margin and 1 km outside margin are unchanged;
- the curve store is `MultiStateCurveStore`: the bundled store plus every installed pack, re-read on every query, so a pack
  installed or deleted while the app runs takes effect immediately;
- Home offers a download when the rider is outside coverage and the manifest has a pack for where they are
  (`StatePackPrompt`; nothing downloads until they tap);
- Settings gets a **Road data** section: Arkansas (included), installed states with size and Delete, states on offer with
  Download and size, storage used, Check for new road data, and the OpenStreetMap attribution link;
- copy is US-wide: "Outside coverage", "RydAR doesn't have curve data for this area yet.", map label "All coverage",
  Road data "Arkansas GIS Office, OpenStreetMap" (`CoverageCopy`). The "Outside coverage" path stays for any place without a pack.

To ship nationwide on by default, set `StatePackManager.defaultManifestURL` to the real manifest, change `defaultEnabled` to `true`, set `appCoverage.nationwide` in `web/content/app.mjs`, change the README line to "Launch coverage: nationwide", and reword the Info.plist location purpose string; `node tools/check-launch-state.mjs` and `LaunchStateTests` fail until all of them agree. Settings hides the Road data download controls when the flag is off, or when it is on with no manifest URL and nothing installed. Two existing test groups pin the Arkansas wording and
set the flag off themselves (`ArkansasCoverageTests`, `StatePackTests`/`MultiStateStoreTests` flag-off cases), so the flip does not break them.

## Bundled vs on-demand (decided from measurements)

Measured RYDC sizes: 32 to 43 bytes per curve; Arkansas 2.98 MB; the largest single state is California (about 29 MB);
the sum over all 50 states and DC is in the results file. SQLite packs for all states are 3.8 GB, so the old format
was never an option. A national file is a few hundred MB: every install would download data for states the rider
never visits, and any refresh would replace all of it. So: **Arkansas bundled, other states downloaded on demand**, each
one verified by sha256 and size before it is moved into place, and each usable offline afterwards.

## Download, verify, install, delete

`StatePackManager` (`ios/RydAR/StatePacks.swift`): fetch the manifest, resolve the pack URL relative to the manifest URL,
download to a temp file, check byte size and sha256 against the manifest, move into
`Application Support/RydAR/StatePacks/<ST>-<sha12>.pack`, update `index.json` atomically, delete the previous version.
Failed checks delete the download and leave nothing installed. `StatePackStore.verify(code)` re-hashes an installed pack.
Delete removes the file and the index entry. Only https and local `file://` URLs are accepted.

## Pack host: configuration and layout

There is **no host yet and nothing points at production.** The manifest URL comes from, in order:
1. the `rydar.statePackManifestURL` UserDefaults value (launch argument `-rydar.statePackManifestURL https://…/manifest.json`);
2. `StatePackManager.defaultManifestURL` in `ios/RydAR/StatePacks.swift` (`nil` today; set it to the https URL when the host exists).
With neither, no network request is ever made.

Static files, any HTTPS static host (S3 + CloudFront, Cloudflare R2, Netlify, GitHub Pages or Releases):

```
https://<host>/<prefix>/manifest.json
https://<host>/<prefix>/packs/AR-<sha12>.rydc     (one per state in the manifest, named by content)
```

Generate exactly this tree (does not upload anything):

```
python3 tools/osm/stage_upload.py          # writes ~/.capy/work/ws3/upload/{manifest.json,packs/*}
```

Caching: pack files are immutable (the name contains the hash) so `Cache-Control: public, max-age=31536000, immutable`;
`manifest.json` short (`max-age=300`). Content types are not checked by the app. Range requests are not needed. Total size is the
"RYDC total" in the results file. Updating a state means uploading its new pack, then the manifest last.

## Rebuilding the data

```
pip install -r tools/osm/requirements.txt
python3 tools/osm/run_all.py                  # 50 states + DC from Geofabrik extracts (resumable)
sh tools/osm/pack_remaining.sh                # RYDC packs, resumable (the slow part, CPU bound; set PYTHON=...)
python3 tools/osm/make_manifest.py            # data/state-manifest.json
python3 tools/osm/make_counts.py              # data/county-counts.json (per-state and per-county curve counts)
python3 tools/osm/report.py                   # docs/results/nationwide-osm.{md,json}
python3 tools/osm/export_web.py --pmtiles     # web layers under ~/.capy/work/ws3/web (not committed)
```

## Testing on a Mac

1. `xcodebuild test -project ios/RydAR.xcodeproj -scheme RydAR -destination 'platform=iOS Simulator,name=iPhone 17'`
   (`StatePackTests`, `MultiStateStoreTests` use a local-file manifest and a real 605-byte Oklahoma pack, no network).
2. Try the whole flow in the simulator: `python3 tools/osm/stage_upload.py`, then edit the Run scheme arguments:
   `-rydar.multiStateCoverage YES -rydar.statePackManifestURL file:///Users/<you>/.capy/work/ws3/upload/manifest.json`
   (copy the `upload` folder to the Mac first). Set the simulator location to a city in a built state (Features > Location > Custom
   Location, e.g. 35.4676, -97.5164 for Oklahoma City): Home says it has no data, offers the pack, Download installs it, and Start
   trip becomes available. Settings > Road data shows the size and Delete.
3. Flag off (default): nothing above appears and the app behaves as before.

## Known limits

- Passes from non-Arkansas curves are **not uploaded** until the pass id check is widened (next section).
- Packs are not deleted when the flag is turned off; they are simply ignored.
- OpenStreetMap data is © OpenStreetMap contributors, ODbL. The app shows the attribution when the flag is on; the website needs the same
  line wherever it shows this data.
- Pack curves carry no OSM `maxspeed` (the field is dropped by RYDC) and surface is paved, or unpaved/unknown (read as unpaved).

## For the pass API (WS8)

`AnonymousPass.isCurveID` accepts `NNN-<n>-<n>` with an Arkansas county code (3 digits, odd, 001..149). Pack curves have ids
`<5-digit county FIPS>-<UTM zone, 1 to 2 digits>-<index, up to 8 digits>` (for example `40109-14-121611`: state 40, county 109, zone 14).
National needs: accept both shapes (`^(\d{3}|\d{5})-\d{1,8}-\d{1,8}$`), validate the 5-digit prefix as a real state+county FIPS
(state 01 to 56 on the Census list, county odd), derive state as the first two digits, and keep the legacy 3-digit Arkansas
shape (state 05). The app side `AnonymousPass.isCurveID` and its tests change with it; until then the app drops non-Arkansas passes locally.
