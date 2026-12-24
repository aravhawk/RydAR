# Release status: v2.0.1 public, v3 candidate

The public version is 2.0.1. This page records checks against the 3.0 (10) pre-release candidate: iOS source `84008f3` and web `c18bf44`, tracked in draft PR [#88](https://github.com/aravhawk/RydAR/pull/88). Results below are labeled by revision. Update this page only when you have the corresponding submission, approval or public release receipt.

| | What it is | Where |
|---|---|---|
| **Public** | RydAR **2.0.1 (build 9)**, nationwide spoken curve warnings | [App Store](https://apps.apple.com/us/app/id6827042655), source at `a9086bf` ([release notes](maintainers/release-2-0-1-build-9.md)) |
| **Candidate** | RydAR **3.0 (10)**: Drive Ready, Curve Brief, Offline Drive, Trip Recap | Draft PR [#88](https://github.com/aravhawk/RydAR/pull/88); iOS source `84008f3`, web `c18bf44`. A local Apple Distribution-signed archive exists and has not been uploaded |
| **Not released** | No App Store submission, approval or release is established by these checks. | |

The candidate is not a production release. Require an exact final source and artifact receipt, on-device validation, performance acceptance, data-rights review, distribution signing and a verified production web preview.

## The v3 loop: Ready → Prepare → Drive → Learn

All four steps run on the phone with the curve data built into the app. None of them needs a route API, an account or a network connection. A GPX file is the only route input.

| Step | What the candidate does | What it does not do |
|---|---|---|
| **Ready** (Home, before a trip) | Home is titled "Parked." and is shown only when no trip is running. It blocks **Start trip** when location permission is missing or denied, when Precise Location is off, while it is still finding a fix, and outside curve-data coverage (`TripReadiness.swift`, from v2). New in v3: a text note when media volume is below the engine's own quiet threshold (0.15) on the iPhone speaker or wired headphones (`ReadyVolume.swift`). The note never blocks **Start trip**. | It does not detect that the car is stopped: "Parked" means "no trip running". It cannot read a car, Bluetooth or AirPlay volume, so it shows nothing for those routes. It never says the volume is fine or that a warning will be heard. |
| **Prepare** (Curve Brief) | Import a GPX file (25 MB limit), open a saved route, or use the bundled demo. A fixed rule ranks matched bends and marks up to three for review first. | It does not read the brief aloud or verify that the vehicle is parked. Missing data, unsuitable roads and gentle routes can all yield no matches. |
| **Drive** (Offline Drive) | Home shows a **Brief ready** card. The existing v2 warning engine uses local position and geometry, not the selected brief. The English utterance spells out speed units and respects assistive speech settings; canonical warning data are unchanged. | It is not turn-by-turn navigation and does not follow the GPX route. |
| **Learn** (Trip Recap) | After a briefed trip, a local recap compares the forecast cues with the cues the engine reports it issued (not proof they were heard), lists misses first, and counts off-route cues. | It is not uploaded. It is not a score of the driver and does not judge driving. |

Read the [v3 product loop](V3_PRODUCT_LOOP.md) for the design and the [demo recording guide](maintainers/v3-demo-recording.md) for the simulated demo.

## What RydAR computes and what it takes from others

| RydAR computes | It uses, from outside |
|---|---|
| Curve extraction from road centerlines, each curve's radius and turn angle (`tools/osm`, `tools/sources`) | Road centerlines: OpenStreetMap (ODbL), US Census TIGER/Line, FHWA HPMS, ten state or district agency datasets, and the Arkansas GIS Office. See [Data, counts and licenses](DATA_AND_LICENSES.md). |
| The suggested speed, V = √(15R(e + f)) (`ios/RydAR/Screening.swift`) | Nothing. No posted limits, no advisory signs, no speed-limit API. |
| Lossless offline packaging into one 198 MB file, `us.rydu` (`tools/rydu`) | GitHub Releases hosts the pinned file for builds (`data-us-exact-v1`). The app never downloads it. |
| Matching the phone to a curve, timing and grouping cues (`TripEngine.swift`) | iOS Core Location (GPS speed and position). Apple's speech voices (`AVSpeechSynthesizer`). |
| Optional road-surface check (Driver mode) | The phone camera and a Core ML model trained on third-party datasets ([credits](camera-model-credits.md)). |
| BendAhead ranking, Trip Recap | A GPX file you import. No route API, no Waze, Google or Apple routing. |

The Driver-mode map background is Apple MapKit. Map tiles may need a network; the warnings do not. A blank map offline has not been tested on a device.

## Evidence for the candidate, and what it does not show

These receipts are from Linux replays, simulators or hosted CI, not field measurements.

- **Tested pre-release candidate `5f138c5`.** [Hosted CI](https://github.com/aravhawk/RydAR/actions/runs/51406220960) passed: 570 iOS tests passed, one skipped, none failed; all 136 web tests passed. The iOS tree and pinned original road assets are byte-identical to `c98592e`, whose formal launch comparison is in progress. Exact final distribution, physical device/audio and performance gates remain open. Data redistribution rights are not cleared by these checks.
- **Current iOS source `84008f3`.** It differs from `5f138c5` only in a three-line Curve Brief copy change (`BriefCopy.swift`, `Localizable.xcstrings`). Physical-device and prospective performance checks for it are still pending.
- **Synthetic million-pair parity, separate from the national pilot below.** `tools/validation-lab/batch.py` (orchestrator `d6a7d29`, Swift 6.4.3, 8 workers, 49.6 min) replayed 1,000,000 paired episodes on 10,000 invented bends (2 directions, 5 speeds, 10 GPS regimes) through native builds of `a9086bf` and `5f138c5`: 2,000,000 engine runs, 1,000 of 1,000 shards sealed, 0 paired-output mismatches, 0 missing, extra or duplicate records. Plan sha256 `37fefdda…5116`, receipts chain `864fb20d…5a46`. Invented geometry only, no independent labels: this is build-to-build parity, not warning accuracy or field safety.
- **Earlier app source `9692ad9`.** The Wet road switch has a trailing inset to keep its rounded edge inside the Drive scroll view. Two focused native iPhone 18 Pro simulator tests passed (English dark and Spanish large accessibility text); both reached and toggled the switch. The development-signed archive verified and installed in place on a physical iPhone; an offline launch attempt was denied by iOS security. The development certificate required online verification; launch subsequently succeeded after restoring connectivity. This does not establish offline warning, real GPS or audio performance for the current candidate.
- **Earlier candidate `298a507`.** [Hosted iOS and web/tools CI](https://github.com/aravhawk/RydAR/actions/runs/51050331206) passed; iOS executed 525 tests (524 passed, one skipped, none failed). Canonical output matched v2 byte-for-byte on 121 GPX warning records and 11,724 synthetic warning records. The intentional English utterance-only unit expansion and the assistive speech preference are not covered by canonical parity; [separate speech checks](https://github.com/aravhawk/RydAR/actions/runs/51071034130) verify simulated speech, not phone or car audio.
- **Earlier `298a507` paired simulator performance is not a clearance.** [Run 51050719760](https://github.com/aravhawk/RydAR/actions/runs/51050719760) timed out after recovering four paired rounds. Three usable launch rounds showed a slower candidate first frame, 3.776 to 4.023 s pooled median; engine results were mixed by round. Do not extrapolate to an iPhone or infer battery use. The Netlify preview checks on #87 failed; GitHub web CI passing is not a working deploy preview.

### Historical baselines

- **Historical v2 alert comparison.** `bash tools/brief/parity.sh --full` at `1b83d0c` against 2.0.1 build 9 (`a9086bf`): 121 spoken warnings on 65 GPX drives and 11,724 on 4,000 seeded drives, byte-identical, and 41 alert-path files unchanged. Receipts: [docs verification](maintainers/docs-verification-1b83d0c.md).
- **Hosted CI at `1b83d0c`.** [Run 51003944157](https://github.com/aravhawk/RydAR/actions/runs/51003944157): `web-and-tools` passed, and `ios` passed 511 tests with 1 skipped on an iPhone 17 Pro simulator, iOS 26.5, Xcode 26.6. The Netlify preview checks on the PR reported failure; no site deploy is part of this candidate.
- **National audit and 10,000-episode simulation.** [Run 50994029433](https://github.com/aravhawk/RydAR/actions/runs/50994029433) (branch `wip/alfred-national-pilot-20261222`, v3 side `4afe62d`, v2 side `a9086bf`). It read every record in the shipped store composition and reconciled **10,492,379 warnable curves** with `web/content/curve-totals.json`, county by county, with 0 mismatches. In 10,000 simulated episodes per arm, v2 and v3 spoke identical cues in all 10,000. The simulator defined 13,405 cues as needed; **12,642** (94.3%) were covered in time, counting cues grouped into a range and cues covered by the bend before. **742** were missed and **21** were late. "Needed" is the simulator's own definition, from simulated drivers on simulated corridors. This is not a field miss rate, and it does not show that RydAR prevents crashes or improves safety. The run was against `4afe62d`, not `1b83d0c`; the alert path is the same in both (parity above).
- **Not measured:** battery use on an iPhone, iPhone CPU and memory for v3, cold launch on an older iPhone, real GPS loss, audible speech in a car, App Store download size for 3.0, and native-speaker Spanish review of the 52 new strings.

## BendAhead: the learned model lost, the shipped forecast is a fixed rule

There are two different things called BendAhead. Do not mix them up in copy.

- **The research model (BendNet, PR #80, `ml/bendahead`)** was trained on Argoverse 2 and scored on the sealed cities (Pittsburgh, Washington, D.C.) by one frozen model (run `14b4dd0c`). The seal was opened twice for that same model: eval run 50529221750, then an unintended re-score, 50530618037, started when the merge to main carried `trigger.json` (fixed by #83). Both produced identical tables, and nothing was retrained or tuned between them (`ml/bendahead/seal_log.jsonl`). Reviewing the top 10% of bends by its rank caught **11.9%** of observed slowdowns. The best fixed rule caught **11.6%**, and the same model with road order removed caught **13.6%**. The target of +10 points was not met, and the order-removed control did better. This is a negative result. Its weights are research-only (CC BY-NC-SA 4.0 data terms) and nothing in `ios/` uses them. Full tables: [ml/bendahead/README.md](../ml/bendahead/README.md).
- **The forecast in the v3 app (`ios/RydAR/BendAhead.swift`)** has no weights and was not trained. It runs the engine's own advice and cue rules over the route, with a stated planning speed (Cruise, default 55 mph) and 1 m/s² acceleration. It is a deterministic forecast. It does not learn speeds and it was not validated against real drivers.

## How RydAR compares with other apps

Other apps already warn about curves. RydAR is not the first or only one, and no claim of a full suite that nobody else has is supported.

- **Waze** shows sharp-curve alerts among its road-feature alerts. Its help page says road features are added from partner and map-editor reports, and that Waze may not know about one that was not reported ([Waze Help](https://support.google.com/waze/answer/14964557)). Full Waze navigation uses a data connection ([Waze Help](https://support.google.com/waze/answer/6071177)). Do not say Waze has no curve warnings.
- **Rods: Corner & Road Alerts** calls out corners as pace notes, previews a planned or imported GPX route, saves routes, works offline after a region download, and has a Free Roam mode ([App Store](https://apps.apple.com/us/app/rods-corner-road-alerts/id6758915466)).
- **BMW's Curve Ahead View** with Mapbox analyzes road geometry and driving patterns and caches curves ([Mapbox blog](https://www.mapbox.com/blog/see-the-road-ahead-bmws-curve-ahead-view-with-ehorizon)).
- **MotoCurve** has route and curve alerts and ride summaries ([App Store](https://apps.apple.com/us/app/motocurve-motorcycle-gps/id6819513677)). **CoRider** shows curve severity before a route and speaks it ([App Store](https://apps.apple.com/us/app/corider-moto/id6805353024)).

What RydAR can say and back with this repository:

- A precomputed pipeline from road geometry to a physics speed to an on-device cue engine, all of it in this repository.
- All US curve records are inside the app. There is no region to pick and nothing to download before a trip.
- The method is open and reproducible: the builders, the packing, the engine replay and the parity gates run from a clean checkout ([verification](maintainers/docs-verification-1b83d0c.md)).

There is no evidence in this repository that RydAR improves safety, that drivers prefer it, or that the BendAhead model beats a fixed rule.

## Compute, bandwidth and data updates

- **During a trip:** GPS from Core Location, lookups in the memory-mapped curve file for each fix, and speech. Linux replay of the engine: p50 about 0.1 ms per fix on a server CPU ([v3 product loop](V3_PRODUCT_LOOP.md#performance)). That is a host number, not an iPhone number.
- **Bandwidth:** warnings, the brief and the recap use none. The network is used only for the optional anonymous curve sharing (off until you tap Share; never for Teen trips), Driver-mode map tiles, road-report email if you send one, and the App Store download itself. The 3.0 download size has not been read from App Store Connect.
- **Data updates:** the curve file ships inside the app and changes only with an app update. The file is a snapshot. It does not know about construction, closures, detours or new roads ([road data updates](DATA_UPDATES.md)).
- **Battery:** not measured on an iPhone. In Low Power Mode or when the phone is hot, the camera check turns off and the screen redraws less often; warnings are unchanged (`PowerPolicy.swift`). Do not turn simulator or Linux numbers into battery claims.

## What we must not say

- That RydAR makes a road safe, prevents crashes, or that a silent stretch is safe. Silence can mean no curve data, a private road, a ramp, a curve the engine skipped, lost GPS, or a missed cue.
- That v3 is released, or that any v3 screenshot shows a real drive, before it is true.
- That the dataset has 10,492,379 unique bends. It has 10,492,379 warnable curve records; see [Data, counts and licenses](DATA_AND_LICENSES.md).
- That RydAR is the first or only app with curve warnings, route previews or trip summaries.

## Open issues found while checking the docs

None of these block the candidate by themselves. App and copy changes belong to the product lane; this list only records them.

| Issue | Where | Owner |
|---|---|---|
| ~~Ambiguous no-bends copy~~ **Fixed in 27f1390:** the brief now says it found no bends it would warn for, that the road may be gentle or the curve data missing or out of date, and to drive for what you see. It still does not list skipped private roads or ramps. | `CurveBriefScreen.swift` | Product |
| ~~Read brief aloud did not check that the car is stopped~~ **Removed in 27f1390.** RydAR cannot confirm a parked car on Home, so the brief is no longer spoken. | `CurveBriefScreen.swift` | Product |
| ~~Credits omit the agency sources~~ **Fixed in 27f1390:** Credits list the 11 agencies (10 in the national file, plus the Arkansas GIS Office) with license or terms and a modification note. CC BY-SA 4.0 (CDOT) ShareAlike scope for derived curve records is still an open legal question. | `DashCreditsScreen.swift` | Product, owner |
| ~~Reset footer omits saved routes~~ **Fixed in 27f1390:** footer and privacy text name saved routes. The website's privacy page list still omits them (web change, not made on this candidate). | `SettingsScreen.swift`, `web/content/pages.ts` | Product |
| No screen shows a road-data date, for Arkansas or the national file. | `RoadDataFreshness.swift`, [road data updates](DATA_UPDATES.md) | Product |
| The App Store name is "RydAR: Safe Driving". "Safe" can read as a safety promise. | `web/content/app-store.ts` | Owner |
| What's New for 3.0 does not mention the Drive Ready low-volume note. | `web/content/app-store.ts` | Product |
| `tools/ci/fetch_us_rydu.sh` fails on Linux hosts without `shasum`. CONTRIBUTING gives a workaround. | `tools/ci/fetch_us_rydu.sh` | Product |
| [V3_PRODUCT_LOOP.md](V3_PRODUCT_LOOP.md) still has a "Dec 21 ship status" table with "what ships" wording. Bend B's radius is 220.7 ft: that doc rounds it to 221 ft, and `replay brief` truncates it to 220 ft. | product doc | Product |
| `ios/RydAR/MODEL_NOTICE.md` still says "On `conrad/integration`". It is an app resource, so it was not edited here. | `ios/RydAR/MODEL_NOTICE.md` | Product |
| The Netlify preview checks on PR #85 report failure. Production deploys are not part of this candidate. | PR #85 checks | Product |
| Native-speaker Spanish review, physical-iPhone screenshots, audio in a car, battery, older-iPhone performance and the 3.0 download size are all unmeasured. | [asset checklist](maintainers/release-assets-checklist.md) | Product |
