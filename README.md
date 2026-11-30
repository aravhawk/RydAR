# RydAR

Spoken curve-speed warnings for iPhone drivers. Free, no account, no ads.

[RydAR on the App Store](https://apps.apple.com/us/app/id6827042655) · [rydar.org](https://rydar.org)

RydAR listens to your location during a trip you start and speaks a suggested speed before a tight curve, for example "Slow to 25 mph for the curve ahead." The suggested speed is worked out from the curve's radius and the road surface. It is a guide, not a posted limit.

**Launch coverage: Arkansas only.** The version on the App Store warns on Arkansas roads, and its curve data is built into the app. The nationwide map is built for version 2, which has not been released. The website at [rydar.org](https://rydar.org) has a public curve map with a page for each state.

## How it works

- **Curves.** Each bend in the road data has a radius and a turn angle. The app screens the road ahead of the phone against a curve database stored on the device, so a trip never waits on a network.
- **Speed.** The suggested speed comes from the standard design relation V = √(15R(e + f)), with the radius R, banking e and side friction f. Unpaved roads use a lower friction value. The formula lives in `ios/RydAR/Screening.swift`.
- **Timing.** A warning is spoken about 12 seconds before the bend, clamped to between 100 and 450 meters. It stays silent when there is too little road left to be useful.
- **Driver mode** shows the curve on screen and can run an optional camera check of the road surface (paved or unpaved, plus water, snow or rough road) with a model that runs on the phone. Camera frames are shown, never saved or uploaded.
- **Teen driver mode** speaks the same warnings, buzzes twice before each one, and has no camera and no curve display, so the screen can sleep.

## Privacy

- No account and no ads. Location is used only while a trip is running, and only When In Use.
- Sharing anonymous curve data after a trip is off until you turn it on. Trips in Teen driver mode are never shared.
- Camera frames never leave the phone.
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
cd web && npm ci && npm run check && npm run build && npm test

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
| `web/` | Public map and information pages, and the anonymous-pass API (Vercel project root) |
| `ml/` | Camera model training, evaluation, labeling and Core ML conversion |
| `tools/` | Road-data builders, the compact on-device formats, the Swift warning replay, and CI helpers |
| `data/` | Published state and county counts and the state build configuration (not the raw sources) |
| `fixtures/` | GPX routes and expected results for replay and simulator tests |
| `Contracts/` | Curve table and anonymous-pass schemas |
| `docs/` | Documentation index: [docs/README.md](docs/README.md) |

Engineering results, each with the command that reproduces it, are in [docs/CONRAD_RESULTS.md](docs/CONRAD_RESULTS.md). State-by-state data sources and their licenses are in [docs/data-sources/STATES.md](docs/data-sources/STATES.md).

## Data and credits

- **Arkansas:** [Arkansas GIS Office](https://gis.arkansas.gov/) road centerlines.
- **Other states:** [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors (ODbL, via Geofabrik extracts), US Census Bureau TIGER/Line roads, and the FHWA Highway Performance Monitoring System. Where a state publishes road data under terms that allow it, the nationwide build uses it as well; the per-state sources and the ones excluded for license reasons are listed in [docs/results/app-licensing.md](docs/results/app-licensing.md).
- **Camera model:** the road-surface model was trained with the Road Surface Classification Dataset (RSCD): Zhao et al., *IEEE Transactions on Intelligent Transportation Systems*, 2023, [doi:10.1109/TITS.2023.3264588](https://doi.org/10.1109/TITS.2023.3264588). RSCD is released under CC BY-NC. The model also uses data from RTK and RTK-Q (Universidade Federal de Santa Catarina), Bhutad and Patil, Kroeker, and Pareja Prieto, with the RepViT backbone (Wang et al., CVPR 2024). Credits and terms: [docs/camera-model-credits.md](docs/camera-model-credits.md). The same credits appear in the app under Settings, About, Camera model credits.

## License

RydAR is open source under the [MIT license](LICENSE), Copyright (c) 2026 Arav Jain, Heram Nagabhairu, and Aarush Divakarla. The bundled RSCD-trained camera model weights are trained on CC BY-NC data, are non-commercial, and are not covered by the MIT license; see [ios/RydAR/MODEL_NOTICE.md](ios/RydAR/MODEL_NOTICE.md).

## Team

RydAR is built by Arav Jain ([@aravhawk](https://github.com/aravhawk)), Heram Nagabhairu, and Aarush Divakarla. To contribute, read [CONTRIBUTING.md](CONTRIBUTING.md). Report security issues privately as described in [SECURITY.md](SECURITY.md).
