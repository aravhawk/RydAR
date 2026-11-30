# WS18: iOS simulator testing on hosted macOS

The unit matrix, unsigned Release archive and bundled-model parity passed. The UI harness ran on hosted simulators and produced screenshots and drive traces, but not all UI scenarios passed.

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

Core ML parity compares runtime numbers, not road-photo accuracy or Neural Engine usage. XCUITest can inject app audio notifications and exercise background/return, but it cannot place a call, use Siri, change a real audio route, feel haptics or reproduce real GPS noise. See [the Mac and iPhone checklist](../MAC_CHECKLIST.md).

## Current failure triage

Evidence from the [flow job on run 46384764223](https://github.com/aravhawk/rydar/actions/runs/46384764223):

- **Audio banner and interruption continuity — harness.** No manual injection events reached the app. Instead one test landed on the paused screen and the other on Review, consistent with DEBUG overlay coordinates hitting Pause and End Trip. The independent automatic interruption recorded an injection, so the replacement harness uses a DEBUG-only trigger after the first engine warning. It asserts the exact injection sequence before asserting that location fixes continue.
- **Onboarding km/h — unresolved.** XCTest found the button and tapped, but `isSelected` stayed false. The replacement test checks whether the actual visible segment is hittable and verifies the stored choice in Settings. This separates a transient accessibility state from a real persistence failure.
- **Oklahoma pack — suspected app lifecycle issue, not proven.** Home reported out-of-coverage under the multi-state flag but exposed no pack prompt. The app posted normal test events yet no manifest diagnostics, and the server's only HTTP 200 was from the pre-test curl probe. Home attaches the refresh task to a prompt whose body is empty before the manifest loads. The follow-up tests whether Settings offers the pack when Home fails, to distinguish Home task scheduling from a failed manifest fetch.
