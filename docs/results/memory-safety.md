# Release memory safety

**Real-phone memory check still needed: yes.** The measurements below don't establish iPhone jetsam headroom with the physical camera, preview, real Core ML execution, MapKit and background transitions running together.

All footprints use MiB (2²⁰ bytes). Process memory is not installed RAM. Simulator process peaks describe the tested workload on macOS, not how much memory iOS will let the app use.

| Test | Workload | Budget | Peak physical footprint | End state | Run | Caveats |
| --- | --- | --- | --- | --- | --- | --- |
| Mac simulator Release | Multi-state drive with map | None enforced | 149.71 MiB | Trip active at 2 h | [WS23-C archived samples](ws23-c-soak/process.csv) | Host pressure changed during the run. A model was mapped, but live camera predictions weren't validated. |
| Hosted simulator Release | Old Wire Road loop, map on, camera off | Reporting threshold only | 110.50 MiB sampled | Trip unpaused at 2 h, but the end screenshot showed GPS warnings paused | [46585155546](https://github.com/aravhawk/rydar/actions/runs/46585155546) | The test failed the sampling assertion: 14 of 241 samples timed out. |
| Hosted simulator Release control | Diverse corpus drive, map on, camera off | None enforced | Pending | Pending | [46617487367](https://github.com/aravhawk/rydar/actions/runs/46617487367) | Separate control without simulated memory warnings. |
| Hosted simulator Release budget | Diverse corpus drive, map on, camera off; simulated memory warnings at 60 and 90 min | 400 MiB target | Pending | Pending | [46620015036](https://github.com/aravhawk/rydar/actions/runs/46620015036) | Native enforcement must pass readback and an overrun control. Otherwise a sampled host guard enforces the threshold at sample times only. |
| Hosted simulator Release Instruments | First 30 min of the budget workload on a separate runner | None enforced | Pending | Pending | [46620016801](https://github.com/aravhawk/rydar/actions/runs/46620016801) | Instrumented footprint includes measurement overhead. Mapped image bytes aren't persistent allocation bytes. |
| Hosted simulator Release camera | RoadSurfaceV2, 5,000 synthetic input frames at the app's input size and cadence | None enforced | Pending | Pending | [46620425933](https://github.com/aravhawk/rydar/actions/runs/46620425933) | Simulator inference has no iPhone ANE and doesn't pin the backend to CPU-only. It doesn't measure hardware capture, preview or iPhone GPU/ANE allocation and isn't an upper bound for iPhone activation memory. |

## What the map evidence shows

The Mac simulator's slope went from +39.53 MiB/h after warm-up to +5.53 MiB/h over its final 30 min. VectorKit polygon groups and GeoServices vector tiles grew, while named Core ML and audio allocations were flat and both leak snapshots showed 58 blocks totaling 1,856 bytes. That makes MapKit the leading explanation, but slowing isn't a plateau and the Mac was under memory pressure. The available Old Wire samples were flat (−0.065 MiB/h), but an already-seen road doesn't exercise changing map tiles and the test missed samples.

The drive glance map has a single user marker and no app-managed collection of map tiles, overlays or annotations ([implementation](../../ios/RydAR/ScreenComponents.swift)). It does recenter on location updates. Don't change it on the strength of a pressure-contaminated slope. The hosted checks test for growth across changing regions and whether memory drops after the simulator warning command. A successful command alone doesn't prove delivery to RydAR; a drop alone doesn't prove an upper bound.

## iPhone estimate, not a hardware measurement

The deployment target is iOS 17.0; iPhone XR and SE (2nd generation) are among the supported 3 GB models. Apple [describes per-process and system-pressure jetsam](https://developer.apple.com/documentation/xcode/identifying-high-memory-use-with-jetsam-event-reports), but doesn't publish a fixed foreground threshold per model. For scale, community tests report [1,792 MB for XR on iOS 12.1](https://stackoverflow.com/questions/5887248/ios-app-maximum-memory-budget) and [about 1,384 MB for SE (3rd generation)](https://rorklab.net/en/articles/rork-dev/rork-jetsam-event-report-memory-limit-design). Use the lower figure (roughly 1,320 MiB if MB is decimal) for comparison only, not a guaranteed minimum.

Until the camera test finishes, the table carries an illustrative **+100 MiB** camera allowance, not a measured increment or cap. The input is the camera-off budget proxy: round the first Mac sample (68.85 MiB) up to 72 MiB, its +39.53 MiB/h slope up to 40 MiB/h, and its 149.71 MiB peak up to 150 MiB.

| Scenario | 2 h calculation | 8 h calculation |
| --- | ---: | ---: |
| Map plateaus at the observed peak | 150 + 100 = **250 MiB** | 150 + 100 = **250 MiB**, if the plateau holds |
| Map keeps growing at the pessimistic early linear rate | 72 + (2 × 40) + 100 = **252 MiB** | 72 + (8 × 40) + 100 = **492 MiB** |

These scenarios leave headroom against the community figure, but neither gives a release guarantee. On a small supported iPhone, measure the camera-on drive with Allocations and periodic [`os_proc_available_memory()`](https://developer.apple.com/documentation/os/os_proc_available_memory) readings. Include foreground/background transitions and route movement. Check the device's jetsam reports if the trip terminates. Extend the run if headroom keeps shrinking or if claiming two-hour device endurance.

## Reproduce

Use the unsigned [temporary memory workflow](../../.github/workflows/conrad-temp-macos-memory.yml) on a `conrad/` branch. Use a dedicated hosted runner. The budget probe sets and reads back a fatal 64 MiB task limit on a throwaway child, touches 128 MiB, and checks for SIGKILL before claiming the app's native 400 MiB limit is effective. The fallback samples `proc_pid_rusage(RUSAGE_INFO_V4)` once per second and SIGKILLs the app if a sample reaches 400 MiB. It isn't a hard kernel cap or a simulation of device-wide pressure. Lifetime peak from the kernel is reported separately and includes app startup.

```sh
# Set REF to the branch containing these workflows, e.g. conrad/integration after merge.
gh workflow run conrad-temp-macos-memory.yml --ref "$REF" -f mode=budget
gh workflow run conrad-temp-macos-memory.yml --ref "$REF" -f mode=instruments
gh workflow run conrad-temp-ws24-camera.yml --ref "$REF"
gh run download 46620015036 -n ws24-budget
gh run download 46620016801 -n ws24-instruments
gh run download 46620425933 -n ws24-camera-memory
gh run download 46585155546 -n soak-2h
rg -n 'IPHONEOS_DEPLOYMENT_TARGET' ios/RydAR.xcodeproj/project.pbxproj
```

Use the [WS23-C sample and slope commands](../maintainers/release-soak-v2.md#mac-multi-state-diagnostic) for the local map figures; its [report](ios-system-behavior.md#ws23-c-release-soak-and-matrix) records the allocation and leak observations. For Old Wire, read the downloaded `process-summary.json` and screenshot. For WS24, compare the budget `process-summary.json` (including the warning windows and same-PID check) against `ui-summary.json`, playback evidence, and the host and simulator memory log exports. The Instruments artifact contains exported summaries only, not raw traces.
