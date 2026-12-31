# RydAR

Spoken curve-speed warnings for iPhone drivers. Free, no account, no ads.

[App Store](https://apps.apple.com/us/app/id6827042655) · [rydar.org](https://rydar.org) · [Apache 2.0 license](LICENSE)

During a trip you start, RydAR speaks a suggested speed before a tight curve, for example "Slow to 25 mph for the curve ahead." The speed comes from the shape of the road. It is a guide, not a posted limit.

**Launch coverage: nationwide.** All 50 states and DC, offline: the curve data is built into the app. Warnings play only where RydAR has curve data for the road.

| Version | Status |
|---|---|
| 2.0.1 | Public on the App Store |
| 3.0.1 (11) | On `main`, not yet on the App Store. Adds Curve Brief, Trip Recap and readiness checks |

[Release status](docs/RELEASE_STATUS.md) records what was verified for each release and what was not.

## Use it

1. Install [RydAR from the App Store](https://apps.apple.com/us/app/id6827042655) (iOS 17 or later).
2. Set it up while parked. Allow location "While Using the App" with Precise Location on.
3. Tap **Start trip** and choose a mode:
   - **Driver** speaks warnings, shows the curve on screen, and can run an optional on-phone camera check of the road surface.
   - **Teen driver** speaks the same warnings, buzzes twice before each one, and has no camera or curve display.

Version 3 adds **Curve Brief** (import a GPX route and see its tight bends before you leave) and **Trip Recap** (compare that forecast with what was actually cued). There is no turn-by-turn navigation, and the brief does not change live warnings.

## How it works

- **Curves.** RydAR extracts bends from public road centerlines and computes a radius and turn angle for each. The dataset has 10,492,379 curve records from several conflated sources, which is a count of records and not of distinct bends ([data and licenses](docs/DATA_AND_LICENSES.md)).
- **Speed.** V = √(15R(e + f)), from radius R, banking e and side friction f, with lower friction on unpaved roads ([`Screening.swift`](ios/RydAR/Screening.swift)). RydAR does not read posted limits or advisory signs.
- **Timing.** The engine looks ahead based on speed, position and heading. Lead time varies, and a warning can be skipped when there is too little road left.
- **Offline.** Warnings use the phone's GPS and the bundled file. No route API, map-matching service or traffic feed.

More: [what RydAR computes itself](docs/RELEASE_STATUS.md#what-rydar-computes-and-what-it-takes-from-others), [edge cases such as lost GPS and low volume](docs/DRIVING_CONDITIONS.md), and the [v3 design](docs/V3_PRODUCT_LOOP.md).

## Build from source

The website needs Node 26 and pnpm 11.29.2. The Python tools need Python 3.12. The iOS app needs a Mac with Xcode.

```bash
git clone https://github.com/aravhawk/RydAR.git && cd RydAR

# The nationwide curve file the app bundles (198 MB, pinned SHA-256)
bash tools/ci/fetch_us_rydu.sh

# iOS (Mac only): open the project, pick the RydAR scheme and a simulator, Run
open ios/RydAR.xcodeproj
xcodebuild test -project ios/RydAR.xcodeproj -scheme RydAR \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:RydARTests

# Website and pass API
(cd web && pnpm install --frozen-lockfile && pnpm run check && pnpm lint && pnpm run build && pnpm test)
(cd web && pnpm dev)   # http://localhost:3000

# Python tools and ML, inside a virtual environment
python -m pip install scipy matplotlib -r tools/requirements.txt
python -m pytest tools/tests tools/study tools/compact tools/rydu tools/sources -q
python -m unittest discover -s tools/stats
python -m unittest discover -s ml/tests -t .
python tools/ci/check_doc_links.py
```

Replace `iPhone 17` with any name from `xcrun simctl list devices`. Linux notes, the warning replay (which runs the app's engine without Xcode) and the safety rules for changes are in [CONTRIBUTING.md](CONTRIBUTING.md). To try Curve Brief, open **Curve Brief** → **Demo route** in the app, or see the [demo recording guide](docs/maintainers/v3-demo-recording.md).

### Environment variables

Building and testing need none. The pass-upload API reads these when you run it yourself:

| Variable | Purpose |
|---|---|
| `DATABASE_URL` (or `POSTGRES_URL`) | Postgres connection for uploaded passes |
| `PASS_CHALLENGE_SECRET` | Signs upload challenges; at least 32 characters |
| `APP_ATTEST_APP_ID` | Optional. App ID to accept, if not RydAR's |
| `APP_ATTEST_ALLOW_DEVELOPMENT` | Optional. `1` also accepts development App Attest keys |

`pnpm dev` serves the pages only. Use `netlify dev` (Netlify CLI) to run the API function too.

## Agent Setup / Install Prompt

Paste this into Claude Code, Codex or Grok Bot:

```text
Set up RydAR from source and verify it.

1. Run: git clone https://github.com/aravhawk/RydAR.git && cd RydAR
   Read README.md and CONTRIBUTING.md before changing anything.
2. Run: bash tools/ci/fetch_us_rydu.sh   (downloads 198 MB and checks its SHA-256)
3. Website: with Node 26 and pnpm 11.29.2, in web/ run
   pnpm install --frozen-lockfile && pnpm run check && pnpm lint && pnpm run build && pnpm test
4. Python: in a new Python 3.12 virtual environment, install with
   python -m pip install scipy matplotlib -r tools/requirements.txt
   then run the Python test and doc-check commands from "Build from source" in README.md.
5. iOS, only on a Mac with Xcode: run the xcodebuild test command from README.md
   on a simulator listed by `xcrun simctl list devices`.
6. Start `pnpm dev` in web/, confirm http://localhost:3000 loads, then stop it.

No environment variables or secrets are needed for any step above. Ask me before
setting any (see "Environment variables" in README.md), and never invent or commit
them. These steps rewrite web/public/sitemap.xml and may add web/AGENTS.md; do not
commit either. Report what passed, failed and was skipped.
```

## Privacy

- No account and no ads. Location is used only When In Use: on Home to check that a trip can start, and during a trip you start.
- Curve sharing is off by default. If you opt in, RydAR may send curve ID, direction, approach speed, hour and app version in a shuffled batch after an eligible Driver trip. Turning sharing off discards pending uploads. Teen driver trips are never shared.
- Camera frames are never saved or uploaded.
- Imported GPX files (version 3) and the Trip Recap stay on the phone. The app does not send raw GPS traces to RydAR.
- What the server keeps is written down in [SECURITY.md](SECURITY.md) and [the privacy notes](docs/privacy/teen-and-release.md).

## Safety

RydAR is a driving aid, not a substitute for attention. Suggested speeds come from the shape of the road, not from posted limits or advisory signs, and gravel, weather, tires or GPS error can call for slower. The road data is a saved snapshot: it does not know about construction, closures, detours or new roads. Set up the app while parked, and drive for what you see. A silent stretch is not a safe one: it can mean no curve data, a private road or ramp, lost GPS, or a missed cue. RydAR does not prevent crashes and makes no claim that it improves safety.

## Repository map

| Path | What it is |
|---|---|
| `ios/` | SwiftUI app, Live Activity, tests, bundled curve database and camera model |
| `web/` | [rydar.org](https://rydar.org): curve map, information pages and the anonymous-pass API (hosted on Netlify) |
| `ml/` | Camera model training, evaluation and Core ML conversion |
| `tools/` | Road-data builders, on-device data formats, the Swift warning replay and CI helpers |
| `data/` | Published state and county counts and build configuration (not the raw sources) |
| `fixtures/` | GPX routes and expected results for replay and simulator tests |
| `Contracts/` | Curve table and anonymous-pass schemas |
| `docs/` | [Documentation index](docs/README.md) |

## Data and credits

- **Road data:** [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors (ODbL, via Geofabrik extracts), US Census Bureau TIGER/Line, and the FHWA Highway Performance Monitoring System outside Arkansas. Ten jurisdictions also use the state or district agency's own centerlines, where its terms allow it (AK, CO, DC, IA, KY, MA, MS, NJ, SD, UT). Arkansas comes from the [Arkansas GIS Office](https://gis.arkansas.gov/). Sources, terms and excluded layers: [data and licenses](docs/DATA_AND_LICENSES.md), [app licensing](docs/results/app-licensing.md) and [state sources](docs/data-sources/STATES.md).
- **Camera model:** trained with the Road Surface Classification Dataset (RSCD). Dr. Tong Zhao gave written permission on 2026-12-01 to use the RSCD-trained model in the free RydAR app only; it does not cover commercial use. See [RSCD credits and citation](docs/CREDITS_TEXT.md) and [camera model credits](docs/camera-model-credits.md).

## License

The [Apache License 2.0](LICENSE), Copyright (c) 2026 Arav Jain, Heram Nagabhairu, and Aarush Divakarla, covers the RydAR source code, scripts and docs. It does not cover these, which keep their own terms:

- **Camera model weights trained with RSCD** (`ios/RydAR/RoadSurfaceV2.mlpackage`, `ios/RydAR/RoadSurface.mlpackage`): CC BY-NC, non-commercial, with written permission for the free RydAR app only. See the [camera model notice](ios/RydAR/MODEL_NOTICE.md).
- **Cleared-only camera model** (`ios/DashModels/RoadSurfaceCleared.mlpackage`, not in any app target): the CC BY 4.0, MIT and Apache 2.0 terms of its training data and backbone. See the [camera model credits](docs/camera-model-credits.md).
- **National road and curve data** (`us.rydu`, release `data-us-exact-v1`; the site's `web/public/data/curves/`; the hosted Hugging Face tiles): ODbL 1.0 for the OpenStreetMap-derived database, plus the terms of US Census TIGER/Line and FHWA HPMS (public domain) and of the 10 state or district agency sources.
- **Arkansas legacy data** (`ios/RydAR/curves.sqlite`, `ios/RydAR/curves.rydc`, `ios/RydAR/ArkansasCounties.json`, `data/arkansas-public-map/`, the site's `AR.json.gz`, the Arkansas part of the hosted tiles, and the demo route built from it): Arkansas GIS Office centerlines; ACF program public-domain statement and current CC BY 4.0 portal notice, with historical source-scope qualifications documented in [data and licenses](docs/DATA_AND_LICENSES.md).

Per-source terms: [data and licenses](docs/DATA_AND_LICENSES.md#licenses-in-this-repository). This list records terms; it is not legal clearance.

## Team and contributing

RydAR is built by Arav Jain ([@aravhawk](https://github.com/aravhawk)), Heram Nagabhairu ([@heramn](https://github.com/heramn)), and Aarush Divakarla ([@GamerXVerse](https://github.com/GamerXVerse)). Read [CONTRIBUTING.md](CONTRIBUTING.md) and the [code of conduct](CODE_OF_CONDUCT.md). Report security issues privately as described in [SECURITY.md](SECURITY.md).
