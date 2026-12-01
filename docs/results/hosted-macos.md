# WS18: iOS simulator testing on hosted macOS

The unit matrix, unsigned Release archive and bundled-model parity passed. The UI harness ran on hosted simulators and produced screenshots and drive traces, but not all UI scenarios passed.

## Post-cleanup integration verification

[Run 46559954292](https://github.com/aravhawk/rydar/actions/runs/46559954292) on `825df3c` passed the study job (2/2) after PR #35 consolidated consent and export into one sheet. Flows passed 16 tests with one expected skip, including first-launch onboarding; the persisted units preference was `metric` after relaunch and Settings agreed. Both screenshot tours passed 8/8.

Drives passed 7/9. Haden spoke all four target speeds; the assertion parsed the grouped cue's 650-foot range as mph. The Oklahoma pack installed and the route spoke one grouped 15 mph cue over 900 feet, against the separate 15/16 mph reference. These were the only failed tests in the workflow's first attempt.

### Drive assertion follow-up

[Run 46584969275, UI drives job](https://github.com/aravhawk/RydAR/actions/runs/46584969275/job/142428992930) on `9daec4c` passed **12/12** on iPhone 17 Pro/iOS 26.5: 9 drive scenarios and 3 transcript parser tests, with no skips. Haden handled 217 fixes, came within 0.62 m of the endpoint, and requested 17, 10 (grouped over 650 ft), 13, and 12 mph in that order. Oklahoma handled 65 fixes and requested the single 15 mph cue covering 900 ft. The full workflow is separate from this completed job.

That full run was not green: Flows had 15 passes, 1 skip, and 1 failure because XCTest lost the audio fallback banner snapshot; System had 55 passes, 3 skips, and 2 failures because the old test expected one Old Wire warning but observed the 11 and 12 mph baseline warnings. See the [system results](ios-system-behavior.md#ws23-b2-drive-system-behavior-simulator) for the revised system test.

The [final-engine standard run 46658416273](https://github.com/aravhawk/RydAR/actions/runs/46658416273) on `0664715` passed all 14 standard jobs. On iOS 26.5, Drives was **12 passed, 0 failed, 0 skipped**; Flows was **16/0/1**; System was **60/0/0**. Haden logged 216 fixes, came within 10.54 m of the endpoint, and requested 17, grouped 10 (650 ft), 13, and 12 mph in order. Old Wire requested 11 and 12 mph; Oklahoma used the separately checked 15 and 16 mph path. The manual soak job was skipped by design; the [separate SE run](ios-system-behavior.md#ws23-b1-installed-upgrade-setup-units-and-offline-coverage) did not pass.

The speed parser now requires a number tied to `mph` or a `Slow to N` cue, so the Haden range cannot be read as speed. The regression uses the spoken transcript from run 46559954292.

Oklahoma's old expectation comes from `GPXReferenceTests`, which feeds the same downloaded fixture to the matcher with 12 m between one-second fixes. The full Swift engine also produces separate 15/16 mph cues with true 12 m spacing (fixes 16/30) and with original GPX waypoints on a clean one-second clock (fixes 19/37). Feeding the raw simulator fix capture from run 46559954292 to the engine reproduces a single 15 mph cue at fix 21, marking both North Shartel Avenue curve IDs (`40109-14-121611`, `40109-14-121612`). This is input-dependent engine grouping, not a simulator-only warning path. The grouping code admits confident bends on the same named road, breaks at the Standard 400 m gap limit or an 8 mph sharper bend, and speaks the lowest speed. PR #33 changes the range, not membership.

The actual simulator cue began about 26 m before the first matcher reference cue, measured southbound. Its 900 ft range is 274.32 m; the farthest stored points of the two warned curves are 203.73 m and 259.78 m from the logged cue position. The UI assertion still requires a 15 mph cue, rejects any cue above 16 mph or later than the reference positions, and checks the spoken group covers both curves. This is simulator/replay evidence, not a road result.

Reproduce from the repository root with Swift 6.2 and the UI drives artifact:

```sh
OUT="$(mktemp -d)"
gh run download 46559954292 -n ui-drives -D "$OUT/ui"
python3 tools/ci/make_test_assets.py --statepack-dir "$OUT"
jq -c 'select(.type=="fix" and .mph>20)' \
  "$OUT/ui/ws18/events/ok-north-shartel-avenue-adult.jsonl" > "$OUT/capture.jsonl"
swift build --package-path tools/replay --product replay
R=tools/replay/.build/debug/replay
ROUTE=fixtures/synthetic/ok-north-shartel-avenue.gpx
"$R" trace --compact "$OUT/OK.rydc" --speed 12 --spacing original "$ROUTE"
"$R" trace --compact "$OUT/OK.rydc" --speed 12 --spacing 12 "$ROUTE"
"$R" trace --compact "$OUT/OK.rydc" --speed 12 --capture "$OUT/capture.jsonl"
```

## Backup two-hour Release soak

[Run 46585155546](https://github.com/aravhawk/RydAR/actions/runs/46585155546) stayed on the active, unpaused trip for **7,211.5 seconds**. The process sampler recorded **227/241** samples from one PID. It measured a **110.5 MiB** peak physical footprint, **335.0 MiB** peak RSS, **35.1%** peak process CPU, and a warm footprint slope of **−0.06 MiB/h**. The job failed the completeness gate because 14 `vmmap` calls timed out during the first 35.5 minutes, not because an observed memory sample exceeded its budget. It recorded zero sampled visible banners; Release did not expose speech or fix counters, so this proves neither warning continuity nor two hours of accepted fixes. This Old Wire-only backup is separate from [the local multi-route Release soak](ios-system-behavior.md#ws23-c-release-soak-and-matrix).

Reproduce with `gh workflow run conrad-temp-macos-ui.yml --ref conrad/integration -f suite=soak-2h`; the `soak-2h` artifact contains the per-process CSV and summaries.

## Earlier integration follow-up after repository cleanup

[Run 46539792713](https://github.com/aravhawk/rydar/actions/runs/46539792713) on `10171dc` passed the study job (2/2) after the harness scrolled both study switches into the viewport. The prior [study failure](https://github.com/aravhawk/rydar/actions/runs/46530011975/job/142256183129) showed the switch's frame extending below the viewport; the screenshot cut off the row under Research. It was the known consent-tap flake, not a changed test or docs path.

Flows were unchanged at 15 passed, 1 failed, 1 skipped: the first-launch screenshot showed the tire choice below the floating Continue bar when XCUI tapped it. SE tours were 7/8 (previously 8/8); the English dark largest-text run alternated between up and down swipes while trying to get the location control clear of the bar. Both point to harness navigation. The follow-up uses the actual Continue button to set the tap boundary, adjusts scroll distance to avoid overshooting, and applies the clearance check to the tire choice.

## Earlier integration run: onboarding controls above the Continue bar

[Run 46495689447](https://github.com/aravhawk/rydar/actions/runs/46495689447) on `94cf45f` passed both screenshot matrices (8/8 each), Haden, all six unit jobs, the unsigned Release archive, and both Core ML checks. Three UI assertions remained red:

- **First-launch Continue (flows 15 passed, 1 failed, 1 skipped):** Continue stayed disabled after the test tapped a tire choice; likely a harness hit-target issue, not a confirmed app bug. On a clean iPhone, choose “Not sure,” verify Continue enables, then relaunch and check km/h persistence.
- **Oklahoma grouping (drives 8/9):** A downloaded-pack drive spoke one grouped 15 mph cue instead of separate 15 and 16 mph cues. This is a simulator replay/reference mismatch; the grouped 15 mph is the more conservative advice. With a passenger observing on a real phone, check cue timing, spoken range and speed on comparable nearby bends.
- **Study consent (study 1/2):** The consent sheet did not open after one run's test tap; the logged switch frame extended to the bottom of the viewport, consistent with a harness hit-target miss. On a study-enabled iPhone build, scroll the switch fully into view and verify tapping it opens consent.

This run predates [PR #33](https://github.com/aravhawk/rydar/pull/33). That change computes and rounds up the spoken group's coverage range; it changes neither which curves group nor the advisory speed, so it does not explain the Oklahoma grouping. The separate Haden grouped-coverage investigation is in [WS21](haden-grouped-warnings.md).

## Pre-clearance integration run

On `06312ac`, [companion CI 46480677130](https://github.com/aravhawk/rydar/actions/runs/46480677130) passed. [WS18 run 46480677057](https://github.com/aravhawk/rydar/actions/runs/46480677057) passed 439 tests on each of six simulator configurations, with no unit failures or skips. The unsigned Release and both Core ML parity checks passed.

| UI job | Result | Remaining failures |
|---|---|---|
| Flows | 15 passed, 1 failed, 1 skipped | First-launch km/h. The simulator app's `rydar.units` preference was `imperial` before the XCUI tap, after it, and after relaunch; Settings showed the switch off. This proves the observed interaction did not persist, not that the accessibility trait is wrong. Inspect the segmented Picker hit target and its binding setter in `ios/RydAR/OnboardingScreen.swift`; the harness did not establish whether the setter was called. |
| Drives | 8 passed, 1 failed | Haden reached within 10.54 m of the endpoint at 216 fixes. The raw trace contains a 400 ft grouped warning at 10 mph, then 13 and 12 mph, but no standalone spoken 17 mph despite a matched 17 mph advisory at fix 14. The assertion also misparsed the group distance (400) as a speed. RI Poppin John Lane teardown passed. |
| Study | 2 passed | None. |
| Small screenshots | 6 passed, 2 failed | Dark English and light Spanish at largest text: Home still needed location after onboarding; Start trip did not appear. |
| Large screenshots | 6 passed, 2 failed | Dark and light Spanish at largest text: same Home location failure. |

**Safety follow-up: Haden.** [Run 46442273553](https://github.com/aravhawk/rydar/actions/runs/46442273553) completed the route and logged all four spoken advisories. The final run completed it but grouped the first part and omitted the standalone 17 mph speech. The stricter 10 mph message was present. This is consistent with simulator course/cadence affecting grouping, but neither that cause nor behavior on a real road is proven. Have the engine owner replay the recorded fixes and check the grouping decision in `TripEngine.swift`; verify warning timing on a real phone before treating it as resolved.

Oklahoma download/delete and the audio-unavailable banner passed after their fixes. For manual follow-up, see [the Mac checklist](../maintainers/mac-checklist.md).

## Earlier integration verification after PR #31

On integration commit `343371d`, [companion CI 46418357081](https://github.com/aravhawk/rydar/actions/runs/46418357081) passed all jobs, including **437 iOS tests, 0 failures or skips**. In the [dedicated run 46418357151](https://github.com/aravhawk/rydar/actions/runs/46418357151), each of the six unit jobs passed 437 tests; Release and both bundled Core ML models passed. UI jobs published 154 tour PNGs and contact sheets.

| UI job | Result | Remaining failures |
|---|---|---|
| Study | 2 passed | None. PR #31 fixed the consent flow. |
| Flows | 13 passed, 3 failed, 1 skipped | Audio unavailable banner, onboarding km/h persistence, and finding the Oklahoma delete row in Settings. PR #31 fixed the Home offer and download: the app fetched the manifest and `OK.rydc`, enabled Start trip, then the test stopped at the delete-row lookup without scrolling the lazy Settings list. Deletion itself remains unverified. |
| Drives | 8 passed, 1 failed | Oklahoma passed, with 15 and 16 mph warnings across 65 fixes. Haden's observation window stopped before the expected 12 mph spoken warning. |
| Small screenshots | 4 passed, 4 failed | English largest-text tours could not reach the location control at Home; Spanish largest-text tours could not reach the onboarding tread row. Both themes at default text passed in both languages. |
| Large screenshots | 4 passed, 4 failed | English largest-text tours could not scroll the adult option into view; Spanish largest-text tours could not reach the location control at Home. Both themes at default text passed in both languages. |

The Haden source has 216 waypoints, but the integration run stopped at fix 158 while the 12 mph curve was still 258.5 m away. In the [pre-merge trace](https://github.com/aravhawk/rydar/actions/runs/46399371116), the test's summary also missed 12 mph, but the raw event log recorded it at fix 163 (198.5 m). The test estimates duration from route length and reported speed; simulator waypoint cadence can leave it short of the full route. That is evidence of an incomplete observation window, not proof of a dropped warning. Validate complete playback and real-device timing before drawing an engine conclusion.

## Earlier baseline and diagnosis

| Item | Status | Evidence |
|---|---|---|
| 1. Simulator matrix | Done | [Run 46342903150](https://github.com/aravhawk/rydar/actions/runs/46342903150): 425 passed, 0 skipped or failed on each of six combinations. Small: iPhone SE (3rd generation) on iOS 17.5, 18.6, and 26.5. Large: iPhone 15 Pro Max on 17.5, 16 Pro Max on 18.6, and 17 Pro Max on 26.5. The hosted runner had to download the 17.5 runtime. |
| 2. XCUITest | Partial | [Run 46372203981](https://github.com/aravhawk/rydar/actions/runs/46372203981): flows 12 passed, 4 failed, 1 skipped (study-only consent in the normal build); study build 1 passed, 1 failed. Remaining flow failures: onboarding km/h selection, audio-unavailable banner, interruption/route-loss trip continuity, and Oklahoma pack install/delete. Study consent did not open after tapping the switch. |
| 3. GPX drive replay | Partial | [Run 46360317934](https://github.com/aravhawk/rydar/actions/runs/46360317934): 8/9 passed. Old Wire adult/teen spoke the expected 11 mph line first; passenger was silent. Haden spoke targets 17, 10 (in a grouped warning), 13, 12 mph. DC and RI each passed both routes. Oklahoma never reached the drive because the pack prompt did not appear. |
| 4. Screenshot contact sheets | Partial | The `ui-screens-*` artifacts contain PNGs and `ws18/screens/index.html`. Run 46360317934 saved 54 large-device PNGs and passed all four default-text tours; the largest-text tours failed. Run 46372203981 passed 2/8 on SE, with onboarding failures in the other variants. |
| 5. Unsigned Release size/performance | Done | Run 46342903150, `release` artifact. 104.50 MB uncompressed; 42.78 MB zipped, 157.22 MB below the 200 MB comparison threshold. Signing, thinning and actual App Store download size were not measured. |
| 6. Core ML parity | Done for tested model | Run 46342903150, `coreml` artifact. Seven synthetic images; no argmax flips. Max absolute probability difference: material 0.00354, friction 0.01807, uneven 0.00342 for both compute configurations (tolerances 0.02 CPU-only and 0.05 All). After WS17 added a second model to integration, the job compares every bundled road-surface package separately. Hosted parity for the new and cleared packages is not yet verified. |

The [first follow-up run 46381777221](https://github.com/aravhawk/rydar/actions/runs/46381777221) was cancelled before it produced evidence. The table reports observed results, not expected passes from later harness changes. Follow the current checks from [draft PR #29](https://github.com/aravhawk/rydar/pull/29).

## Build size and simulator performance

| Resource | Uncompressed MB | Zipped MB |
|---|---:|---:|
| Arkansas SQLite | 92.47 | 32.96 |
| Core ML | 5.72 | 5.25 |
| Compact Arkansas | 4.02 | 3.65 |
| Executable and frameworks | 2.06 | 0.84 |
| Live Activity extension | 0.09 | 0.02 |
| Localizations | 0.08 | 0.03 |

The production whole-US `us.rydu` is not in this archive. Drive jobs bundle a small, generated test file instead.
After WS17 added a second bundled model, [run 46393083285](https://github.com/aravhawk/rydar/actions/runs/46393083285) measured 114.45 MB uncompressed and 51.81 MB zipped (148.19 MB below the comparison threshold). The two compiled models account for 15.65 MB uncompressed and 14.27 MB zipped.

| XCTest metric | Release | Debug |
|---|---:|---:|
| Launch to responsive first frame (mean, 5 samples) | 4.795 s | 4.710 s |
| Peak physical app memory (mean, 3 samples) | 107.60 MB | 113.48 MB |
| Absolute physical app memory (mean, 3 samples) | 75.11 MB | 75.50 MB |
| CPU time across screens (mean, 3 samples) | 3.980 s | 3.696 s |

Launch variability was about 10% RSD on both builds, so the difference is not evidence that Debug launches faster. CPU instructions and cycles were reported as zero on the simulator and aren't useful. The SE/iOS 26.5 unit job logged `RYDU-MEASURE` against a 219,252-byte, 13,334-curve fixture: open 9.65 ms; 550 m lookup cold p50/p95 0.952/2.922 ms, warm p50/p95 0.945/2.205 ms; lookup by ID 0.08 ms. These are hosted-runner measurements, not iPhone performance.

## What the drives and screenshots prove

The simulator delivers Core Location coordinates and speed, but reports invalid speed accuracy. A DEBUG-only test shim fills it in and derives a bearing from consecutive fixes if course is missing. The simulator's position cadence and reported speed can diverge, so spoken warning distance is approximate. Haden kept all four advisory speeds, but the 10 mph advice was grouped and came after 17 mph in live playback. The deterministic reference separately exercises order and wording. The difference is consistent with simulator cadence and course drift, but that cause is not proven. No warning drop was observed in this comparison. Verify timing on a phone; any reproduced drop is a safety issue.

DC, RI and Oklahoma GPX files are synthetic approaches to curves in repository fixtures. They are neither surveyed routes nor driving recommendations. Downloaded-pack UI and playback in Oklahoma are not verified. WS19 saw the underlying “Camera off” text through the warning banner; [PR #30](https://github.com/aravhawk/rydar/pull/30) fixes the opacity in integration. Hosted screenshot verification of the fix is pending.

Core ML parity compares runtime numbers, not road-photo accuracy or Neural Engine usage. XCUITest can inject app audio notifications and exercise background/return, but it cannot place a call, use Siri, change a real audio route, feel haptics or reproduce real GPS noise. See [the Mac and iPhone checklist](../maintainers/mac-checklist.md).

## Current failure triage

The [follow-up run 46393083285](https://github.com/aravhawk/rydar/actions/runs/46393083285) passed the six-entry matrix, the unsigned archive, and per-package Core ML parity. The original model's maximum error was 0.01807 and WS17's new model's was 0.00635; both passed on seven images with no reported argmax flips. The cleared-only variant still has no dedicated hosted result.

- **Audio continuity — harness fix verified.** The old coordinate taps reached Pause and End Trip instead of injecting notifications. Automatic DEBUG injection logged `interruptBegan`, `interruptEnded`, and `routeLost` in order, and the continuity test passed.
- **Unavailable banner — app presentation or accessibility.** The event log contains the real 11 mph warning and then the `audioUnavailable` injection, but the test never found `audioBanner` with both pieces of copy. Inspect the `AudioNotice` → `LiveTrip` → `TripStatusNotices` path and compare the rendered label against its accessibility label before concluding that nothing was drawn.
- **Onboarding km/h — persistence or tap handling.** The XCUI segment was hittable, and the tap returned normally, but after completing onboarding Settings reported the metric switch off. This isn't merely the segment's `isSelected` attribute. A manual simulator tap can distinguish onboarding's `@AppStorage` write path from XCUI tap delivery.
- **Oklahoma pack — app Home refresh.** Home displayed out-of-coverage copy without a pack prompt. The same session then opened Settings, where the pack appeared; the app recorded `state pack manifest loaded: 1 packs` and the server logged the Settings request after the runner's preflight request. This rules out missing pack data or TLS for that session. Inspect Home's refresh task, currently attached to a prompt whose body remains empty until a matching entry is available.
- **Study consent — suspected app presentation.** On [run 46399371116](https://github.com/aravhawk/rydar/actions/runs/46399371116), XCTest confirmed the switch was enabled, then edge, center, and native-switch taps left the switch off with no consent sheet. Inspect whether the binding setter runs and whether the sheet attached to the Settings list section presents.
- **Largest text — harness traversal in follow-up.** Both devices completed all four normal-size tours. The four largest-text tours on each device failed finding the lazy tread row; the current harness scrolls the list viewport directly before looking for it.
