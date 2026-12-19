# RydAR

Spoken curve-speed warnings for iPhone drivers. Free, no account, no ads.

[RydAR on the App Store](https://apps.apple.com/us/app/id6827042655) · [rydar.org](https://rydar.org)

RydAR listens to your location during a trip you start and speaks a suggested speed before a tight curve, for example "Slow to 25 mph for the curve ahead." The suggested speed is worked out from the curve's radius and the road surface. It is a guide, not a posted limit.

**Launch coverage: nationwide.** Version 2 warns across the United States, 50 states and DC, offline: the curve data is built into the app, with no download and no account. Warnings play where RydAR has curve data for the road. The website at [rydar.org](https://rydar.org) has a page for each state with its curve count and how it was built.

## How it works

- **Curves.** Each bend in the road data has a radius and a turn angle. The app screens the road ahead of the phone against a curve database stored on the device, so a trip never waits on a network.
- **Speed.** The suggested speed comes from the standard design relation V = √(15R(e + f)), with the radius R, banking e and side friction f. Unpaved roads use a lower friction value. The formula lives in `ios/RydAR/Screening.swift`.
- **Timing.** A warning is spoken about 12 seconds before the bend, clamped to between 100 and 450 meters. It stays silent when there is too little road left to be useful.
- **Driver mode** shows the curve on screen and can run an optional camera check of the road surface (paved or unpaved, plus water, snow or rough road) with a model that runs on the phone. Camera frames are shown, never saved or uploaded.
- **Teen driver mode** speaks the same warnings, buzzes twice before each one, and has no camera and no curve display, so the screen can sleep.

## v3: Curve Brief, Offline Drive, Trip Recap

> See the tight bends before you leave. Hear them coming even when you lose signal.

- **Curve Brief.** Before you leave, import a GPX route (or open a saved one or the demo route). RydAR ranks the bends on it with BendAhead, from the curve data on the phone: which bends to review first and where the pace may change. Two equally sharp bends can rank differently because of the road before them.
- **Offline Drive.** Home shows the brief before **Start trip**. The trip and its voice alerts are the v2 ones, unchanged.
- **Trip Recap.** After the trip: the forecast against what was actually cued, priority bends reached and cued, and every miss.

There is no turn-by-turn navigation, and nothing in v3 learns speeds or alters a live alert. Everything works in airplane mode. Design, the parity check against 2.0.1, performance numbers and the Dec 21 ship status: [docs/V3_PRODUCT_LOOP.md](docs/V3_PRODUCT_LOOP.md).

### Build and run v3

```bash
bash tools/ci/fetch_us_rydu.sh                     # the nationwide curve file the app bundles (198 MB, pinned SHA-256)
open ios/RydAR.xcodeproj                           # scheme RydAR, an iPhone or a simulator, Run
xcodebuild test -project ios/RydAR.xcodeproj -scheme RydAR \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:RydARTests/BendAheadTests
```

In the app: Home → **Curve Brief** → **Demo route** (or **Import GPX**) → **Use this brief for the next trip** → **Start trip**. End the trip (Pause, then **I'm parked · end trip**) to see the Trip Recap. To record the airplane-mode demo in a simulator with no taps, run `bash fixtures/brief-demo/record-sim.sh` ([recording guide](docs/maintainers/v3-demo-recording.md) with exact iPhone steps, [expected cues](fixtures/brief-demo/README.md)).

Without a Mac, the model, the recap and the v2 parity gate run on Linux:

```bash
cd tools/replay && swift build -c release --scratch-path build/replay && cd ../..
R=tools/replay/build/replay/release/replay
SHIP="--rydu ios/RydAR/us.rydu --arkansas-legacy ios/RydAR/curves.sqlite --arkansas-outline ios/RydAR/ArkansasCounties.json"
$R brief $SHIP ios/RydAR/DemoRoutes/shaffer-rd-two-bends.gpx            # the ranked brief
$R recap $SHIP --profile legs ios/RydAR/DemoRoutes/shaffer-rd-two-bends.gpx  # drive it through the real engine
bash tools/brief/parity.sh --full                                        # v2.0.1 alerts, byte for byte
(cd tools/replay && RYDAR_CURVES_SQLITE=$PWD/../../ios/RydAR/curves.sqlite swift test --filter BendAheadTests)
```

## Privacy

- No account and no ads. Location is used only while a trip is running, and only When In Use.
- Sharing anonymous curve data after a trip starts only after you tap Share on the Help map curves step. Trips in Teen driver mode are never shared.
- Camera frames never leave the phone.
- Imported GPX routes stay on the phone, are left out of backups, and are removed by Reset all data.
- What the server keeps, and the controls around it, are written down in [SECURITY.md](SECURITY.md) and [docs/privacy/teen-and-release.md](docs/privacy/teen-and-release.md).

## Safety

RydAR is a driving aid, not a substitute for attention. Suggested speeds come from the shape of the road, not from posted limits or advisory signs, and gravel, weather, tires or GPS error can call for slower. The road data is a saved snapshot: it does not know about construction, closures, detours or new roads. Set up the app while parked, and drive for what you see.

## Build and test from source

```bash
# iOS (needs a Mac with Xcode; the deployment target is iOS 17)
open ios/RydAR.xcodeproj
xcodebuild test -project ios/RydAR.xcodeproj -scheme RydAR \
  -destination 'platform=iOS Simulator,name=iPhone 17'

# Website and pass API (Node 24)
cd web && pnpm install --frozen-lockfile && pnpm run check && pnpm lint && pnpm run build && pnpm test

# Python tools and ML (Python 3.12)
python -m pip install scipy matplotlib -r tools/requirements.txt
python -m pytest tools/{tests,stats,study,compact,rydu,sources} -q
python -m unittest discover -s ml/tests -t .
```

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

Engineering results, each with the command that reproduces it, are in [docs/CONRAD_RESULTS.md](docs/CONRAD_RESULTS.md). State-by-state data sources and their licenses are in [docs/data-sources/STATES.md](docs/data-sources/STATES.md).

## Data and credits

- **Most states:** [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors (ODbL, via Geofabrik extracts), US Census Bureau TIGER/Line roads, and the FHWA Highway Performance Monitoring System. Where a state publishes road data under terms that allow it, the nationwide build uses it as well; the per-state sources and the ones excluded for license reasons are listed in [docs/results/app-licensing.md](docs/results/app-licensing.md). Arkansas road centerlines come from the [Arkansas GIS Office](https://gis.arkansas.gov/), as the state page lists.
- **Camera model:** the road-surface model was trained with the Road Surface Classification Dataset (RSCD). Dr. Tong Zhao gave written permission on 2026-12-01 to use the RSCD-trained model in the free RydAR app only; it does not cover commercial use. See the [RSCD credits and paper citation](docs/CREDITS_TEXT.md) and the [full camera model credits](docs/camera-model-credits.md) for the other training datasets and the RepViT backbone. In the app, see Settings → About → Camera model credits.

## License

The RydAR source code is open source under the [MIT license](LICENSE), Copyright (c) 2026 Arav Jain, Heram Nagabhairu, and Aarush Divakarla. The bundled RSCD-trained camera model weights are licensed under CC BY-NC for non-commercial use, not under MIT; see the [camera model notice](ios/RydAR/MODEL_NOTICE.md).

## Team

RydAR is built by Arav Jain ([@aravhawk](https://github.com/aravhawk)), Heram Nagabhairu, and Aarush Divakarla. To contribute, read [CONTRIBUTING.md](CONTRIBUTING.md). Report security issues privately as described in [SECURITY.md](SECURITY.md).
