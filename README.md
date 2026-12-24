# RydAR

Spoken curve-speed warnings for iPhone drivers. Free, no account, no ads.

[RydAR on the App Store](https://apps.apple.com/us/app/id6827042655) · [rydar.org](https://rydar.org)

RydAR listens to your location during a trip you start and speaks a suggested speed before a tight curve, for example "Slow to 25 mph for the curve ahead." The suggested speed is worked out from the curve's radius and the road surface. It is a guide, not a posted limit.

**Launch coverage: nationwide.** The public version, **2.0.1**, warns across the United States, 50 states and DC, offline: the curve data is built into the app, with no download and no account. Warnings play where RydAR has curve data for the road. The website at [rydar.org](https://rydar.org) has a page for each state with its curve count and how it was built.

**Version 3.0 (10) is the next App Store release candidate.** Its archive was built from `7c2f73b` (unchanged source tree now `63b66a4`), integrated in [#88](https://github.com/aravhawk/RydAR/pull/88); the signed build was uploaded to Apple and is processing, not yet submitted for App Review. See [release status](docs/RELEASE_STATUS.md) for verified results and limitations.

## How it works

- **Curves.** Each bend in the road data has a radius and a turn angle. The app screens the road ahead of the phone against a curve database stored on the device, so a trip never waits on a network. The dataset has 10,492,379 curve records. That is a count of records from several conflated sources, not of distinct bends on the ground; see [data, counts and licenses](docs/DATA_AND_LICENSES.md).
- **Speed.** The suggested speed comes from the standard design relation V = √(15R(e + f)), with the radius R, banking e and side friction f. Unpaved roads use a lower friction value. The formula lives in `ios/RydAR/Screening.swift`. RydAR does not read posted limits or advisory signs.
- **Timing.** The engine looks ahead based on speed, position and heading. Actual warning lead time varies, and a warning can be skipped when there is too little road left.
- **Driver mode** shows the curve on screen and can run an optional camera check of the road surface (paved or unpaved, plus water, snow or rough road) with a model that runs on the phone. Camera frames are shown, never saved or uploaded.
- **Teen driver mode** speaks the same warnings, buzzes twice before each one, and has no camera and no curve display, so the screen can sleep.

What RydAR computes itself and what it takes from outside: it extracts curves from public road centerlines (OpenStreetMap, US Census TIGER/Line, FHWA HPMS, ten state agencies, the Arkansas GIS Office), computes each radius and suggested speed, and packs them into one offline file. On the phone it uses GPS from iOS Core Location, Apple's speech voices and, if you turn it on, the camera. It uses no route API, map-matching service or traffic feed. Details: [docs/RELEASE_STATUS.md](docs/RELEASE_STATUS.md#what-rydar-computes-and-what-it-takes-from-others).

## v3 candidate: Ready, Prepare, Drive, Learn

> See the tight bends before you leave. Hear them coming even without cell service.

- **Ready.** Home blocks **Start trip** until location permission, Precise Location, a fix and coverage are in place, and notes when the phone's media volume is low on its own speaker or wired headphones. "Parked" on Home means no trip is running; the app does not detect that the car is stopped.
- **Prepare (Curve Brief).** Import a GPX route, or open a saved one or the demo route. RydAR uses a fixed rule to rank matched bends using the route and its on-device curve data. The brief estimates where the selected planning pace may change; it does not predict how a particular driver will drive.
- **Drive (Offline Drive).** Home shows the brief before **Start trip**. The v2.0.1 warning engine, decisions and advisory values are unchanged in replay. In English speech, the app now reads speed units as words; the banner and warning data are unchanged.
- **Learn (Trip Recap).** After the trip, on the phone: the forecast against what was actually cued, priority bends reached and cued, and every miss.

There is no turn-by-turn navigation, and the brief neither learns driver speeds nor changes live warnings. The candidate BendAhead forecast is a fixed rule, not the research model in `ml/bendahead`, which did not beat a fixed rule in its sealed test. Warnings, the brief and the recap need no network; the Driver-mode map background (Apple MapKit) may. Design and the parity check against 2.0.1: [docs/V3_PRODUCT_LOOP.md](docs/V3_PRODUCT_LOOP.md). Behavior with lost GPS, background, low volume, junctions and other edge cases: [docs/DRIVING_CONDITIONS.md](docs/DRIVING_CONDITIONS.md).

### Build and run v3

```bash
bash tools/ci/fetch_us_rydu.sh                     # the nationwide curve file the app bundles (198 MB, pinned SHA-256)
open ios/RydAR.xcodeproj                           # scheme RydAR, an iPhone or a simulator, Run
xcodebuild test -project ios/RydAR.xcodeproj -scheme RydAR \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:RydARTests/BendAheadTests
```

`fetch_us_rydu.sh` needs `shasum` (macOS has it; on Linux install your distribution's Perl `Digest::SHA` package, or download the file with the command in [CONTRIBUTING.md](CONTRIBUTING.md#the-curve-file)). Use any simulator name that `xcrun simctl list devices` shows; hosted CI uses an iPhone 17 Pro on iOS 26.5.

In the app: Home → **Curve Brief** → **Demo route** (or **Import a route file**) → **Use this brief for the next trip** → **Start trip**. End the trip (Pause, then **I'm parked · end trip**) to see the Trip Recap. The demo route is a simulated drive built from the curve file, not a recorded trip. To record the demo in a simulator with no taps, run `bash fixtures/brief-demo/record-sim.sh` ([recording guide](docs/maintainers/v3-demo-recording.md), [expected cues](fixtures/brief-demo/README.md)).

Without a Mac, the model, the recap and the v2 parity gate run on Linux:

```bash
cd tools/replay && swift build -c release --scratch-path build/replay && cd ../..
R=tools/replay/build/replay/release/replay
SHIP="--rydu ios/RydAR/us.rydu --arkansas-legacy ios/RydAR/curves.sqlite --arkansas-outline ios/RydAR/ArkansasCounties.json"
$R brief $SHIP ios/RydAR/DemoRoutes/shaffer-rd-two-bends.gpx            # the ranked brief
$R recap $SHIP --profile legs ios/RydAR/DemoRoutes/shaffer-rd-two-bends.gpx  # drive it through the real engine
bash tools/brief/parity.sh --full                                        # v2.0.1 alerts, byte for byte (about 14 minutes)
(cd tools/replay && RYDAR_CURVES_SQLITE=$PWD/../../ios/RydAR/curves.sqlite swift test --filter BendAheadTests)
```

Earlier clean-checkout results are recorded in [the historical verification receipt](docs/maintainers/docs-verification-1b83d0c.md). For the current candidate and gate status, see [release status](docs/RELEASE_STATUS.md).

## Privacy

- No account and no ads. Location is used only When In Use: on Home to check that a trip can start, and during a trip you start.
- Curve sharing is off by default. Opt in on the Help map curves step or in Settings. After an eligible Driver trip, RydAR may send curve ID, direction, approach speed, hour, and app version in a shuffled batch. Turning sharing off discards pending uploads. Teen driver trips are never shared.
- Camera frames never leave the phone.
- Imported GPX files and route names (v3 candidate) stay on the phone and are left out of backups. The app does not send raw GPS traces to RydAR. Swipe a saved route to delete it; Reset all data removes them all.
- The Trip Recap is computed and kept on the phone.
- What the server keeps, and the controls around it, are written down in [SECURITY.md](SECURITY.md) and [docs/privacy/teen-and-release.md](docs/privacy/teen-and-release.md).

## Safety

RydAR is a driving aid, not a substitute for attention. Suggested speeds come from the shape of the road, not from posted limits or advisory signs, and gravel, weather, tires or GPS error can call for slower. The road data is a saved snapshot: it does not know about construction, closures, detours or new roads. Set up the app while parked, and drive for what you see. A silent stretch is not a safe one: it can mean no curve data, a private road or ramp, lost GPS, or a missed cue. RydAR does not prevent crashes and makes no claim that it improves safety.

## Build and test from source

```bash
# The curve file the app bundles (needs shasum; see CONTRIBUTING.md on Linux)
bash tools/ci/fetch_us_rydu.sh

# iOS (needs a Mac with Xcode; the deployment target is iOS 17)
open ios/RydAR.xcodeproj
xcodebuild test -project ios/RydAR.xcodeproj -scheme RydAR \
  -destination 'platform=iOS Simulator,name=iPhone 17'

# Website and pass API (Node 24, pnpm 11.29.1 first on PATH: `corepack enable pnpm`)
cd web && pnpm install --frozen-lockfile && pnpm run check && pnpm lint && pnpm run build && pnpm test && cd ..

# Python tools and ML (Python 3.12)
python -m pip install scipy matplotlib -r tools/requirements.txt
python -m pytest tools/tests tools/study tools/compact tools/rydu tools/sources -q
python -m unittest discover -s tools/stats
python -m unittest discover -s ml/tests -t .
python tools/ci/check_doc_links.py
```

Run `tools/stats` with `unittest`, not in the same pytest process as the other folders: both `tools/osm` and `tools/stats` have a module named `states`, and four tests fail when pytest imports the wrong one.

The warning engine can also be replayed without Xcode on Linux (see [tools/replay/README.md](tools/replay/README.md)). A change that touches storage, packing or warning behavior must replay with identical warnings; see [CONTRIBUTING.md](CONTRIBUTING.md).

## Repository map

| Path | What it is |
|---|---|
| `ios/` | SwiftUI app, Live Activity, shared code, tests, and the bundled curve database and camera model |
| `web/` | The curve map home page, information pages, and the anonymous-pass API (Netlify project base) |
| `ml/` | Camera model training, evaluation, labeling and Core ML conversion |
| `tools/` | Road-data builders, the compact on-device formats, the Swift warning replay, and CI helpers |
| `data/` | Published state and county counts and the state build configuration (not the raw sources) |
| `fixtures/` | GPX routes and expected results for replay and simulator tests |
| `Contracts/` | Curve table and anonymous-pass schemas |
| `docs/` | Documentation index: [docs/README.md](docs/README.md) |

Release status and evidence: [docs/RELEASE_STATUS.md](docs/RELEASE_STATUS.md). Engineering results, each with the command that reproduces it, are in [docs/CONRAD_RESULTS.md](docs/CONRAD_RESULTS.md). State-by-state data sources and their licenses are in [docs/data-sources/STATES.md](docs/data-sources/STATES.md).

## Data and credits

- **Road data:** [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors (ODbL, via Geofabrik extracts), US Census Bureau TIGER/Line, and the FHWA Highway Performance Monitoring System outside Arkansas. In ten jurisdictions the build also uses the state or district agency's own centerlines, where its terms allow it (AK, CO, DC, IA, KY, MA, MS, NJ, SD, UT). Arkansas comes from the [Arkansas GIS Office](https://gis.arkansas.gov/). Sources, terms and the layers left out for license reasons: [docs/DATA_AND_LICENSES.md](docs/DATA_AND_LICENSES.md) and [docs/results/app-licensing.md](docs/results/app-licensing.md).
- **Camera model:** the road-surface model was trained with the Road Surface Classification Dataset (RSCD). Dr. Tong Zhao gave written permission on 2026-12-01 to use the RSCD-trained model in the free RydAR app only; it does not cover commercial use. See the [RSCD credits and paper citation](docs/CREDITS_TEXT.md) and the [full camera model credits](docs/camera-model-credits.md) for the other training datasets and the RepViT backbone. In the app, see Settings → About → Camera model credits.

## License

The [MIT license](LICENSE), Copyright (c) 2026 Arav Jain, Heram Nagabhairu, and Aarush Divakarla, covers the RydAR source code, scripts and docs. It does not cover these, which keep their own terms:

- **Camera model weights trained with RSCD** (`ios/RydAR/RoadSurfaceV2.mlpackage`, `ios/RydAR/RoadSurface.mlpackage`): CC BY-NC, non-commercial, with written permission for the free RydAR app only. See the [camera model notice](ios/RydAR/MODEL_NOTICE.md).
- **Cleared-only camera model** (`ios/DashModels/RoadSurfaceCleared.mlpackage`, not in any app target): the CC BY 4.0, MIT and Apache 2.0 terms of its training data and backbone. See the [camera model credits](docs/camera-model-credits.md).
- **National road and curve data** (`us.rydu`, release `data-us-exact-v1`; the site's `web/public/data/curves/`; the hosted Hugging Face tiles): ODbL 1.0 for the OpenStreetMap-derived database, plus the terms of US Census TIGER/Line and FHWA HPMS (public domain) and of the 10 state or district agency sources.
- **Arkansas legacy data** (`ios/RydAR/curves.sqlite`, `ios/RydAR/curves.rydc`, `ios/RydAR/ArkansasCounties.json`, `data/arkansas-public-map/`, the site's `AR.json.gz`, the Arkansas part of the hosted tiles, and the demo route built from it): Arkansas GIS Office centerlines; ACF program public-domain statement and current CC BY 4.0 portal notice, with historical source-scope qualifications documented in [data and licenses](docs/DATA_AND_LICENSES.md).

Details and per-source terms: [docs/DATA_AND_LICENSES.md](docs/DATA_AND_LICENSES.md#licenses-in-this-repository). This list records terms; it is not legal clearance.

## Team

RydAR is built by Arav Jain ([@aravhawk](https://github.com/aravhawk)), Heram Nagabhairu ([@heramn](https://github.com/heramn)), and Aarush Divakarla ([@GamerXVerse](https://github.com/GamerXVerse)). To contribute, read [CONTRIBUTING.md](CONTRIBUTING.md). Report security issues privately as described in [SECURITY.md](SECURITY.md).
