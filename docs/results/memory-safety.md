# Release memory safety

**Real-phone memory check still needed: yes.** The measurements below don't establish iPhone jetsam headroom with the physical camera, preview, real Core ML execution, MapKit and background transitions running together.

All footprints use MiB (2²⁰ bytes). Process memory is not installed RAM. Simulator process peaks describe the tested workload on macOS, not how much memory iOS will let the app use.

| Test | Workload | Budget | Peak physical footprint | End state | Run | Caveats |
| --- | --- | --- | --- | --- | --- | --- |
| Mac simulator Release | Multi-state drive with map | None enforced | 149.71 MiB | Trip active at 2 h | [WS23-C archived samples](ws23-c-soak/process.csv) | Host pressure changed during the run. A model was mapped, but live camera predictions weren't validated. |
| Hosted simulator Release | Old Wire Road loop, map on, camera off | Reporting threshold only | 110.50 MiB sampled | Trip unpaused at 2 h, but the end screenshot showed GPS warnings paused | [46585155546](https://github.com/aravhawk/rydar/actions/runs/46585155546) | The test failed the sampling assertion: 14 of 241 samples timed out. |
| Hosted simulator Release control | Diverse corpus drive, map on, camera off | None enforced | Not measured for 2 h | First run stopped before segment 2; matched rerun pending | [46617487367](https://github.com/aravhawk/rydar/actions/runs/46617487367), [46636213451](https://github.com/aravhawk/rydar/actions/runs/46636213451) | No simulated memory warnings in the control. |
| Hosted simulator Release budget | Diverse corpus drive, map on, camera off; simulated memory warnings at 60 and 90 min | 400 MiB target | Not measured for 2 h | First run timed out finding the app container before setting the limit; rerun pending | [46620015036](https://github.com/aravhawk/rydar/actions/runs/46620015036), [46636202490](https://github.com/aravhawk/rydar/actions/runs/46636202490) | Native enforcement must pass readback and an overrun control. Otherwise a sampled host guard enforces the threshold at sample times only. |
| Hosted simulator Release Instruments | Aborted during the first segment of the budget workload | None enforced | 111.60 MiB kernel lifetime peak in the partial run | No trace; `xctrace` rejected the simulator process on every attempt: `Cannot find process for provided pid: 17344` | [46620016801](https://github.com/aravhawk/rydar/actions/runs/46620016801) | Post-release: get allocation and VM attribution. The partial process sample is not Instruments data. |
| Hosted simulator Release camera | RoadSurfaceV2; 5,000 synthetic 1,280×720 BGRA inputs through the production crop and Vision request path | None enforced | 47.52 MiB process peak, +8.28 MiB versus baseline | Passed; 45.18 MiB at frame 5,000, down 0.28 MiB since frame 500 | [46620425933](https://github.com/aravhawk/rydar/actions/runs/46620425933) | 5 Hz target, 2.82 frames/s achieved; simulator uses the default compute policy, with no iPhone ANE. No hardware capture or preview; not an upper bound for device memory. |

## What the map evidence shows

The Mac simulator's slope went from +39.53 MiB/h after warm-up to +5.53 MiB/h over its final 30 min. VectorKit polygon groups and GeoServices vector tiles grew, while named Core ML and audio allocations were flat and both leak snapshots showed 58 blocks totaling 1,856 bytes. That makes MapKit the leading explanation, but slowing isn't a plateau and the Mac was under memory pressure. The available Old Wire samples were flat (−0.065 MiB/h), but an already-seen road doesn't exercise changing map tiles and the test missed samples.

The drive glance map has a single user marker and no app-managed collection of map tiles, overlays or annotations ([implementation](../../ios/RydAR/ScreenComponents.swift)). It does recenter on location updates. Don't change it on the strength of a pressure-contaminated slope. The hosted checks test for growth across changing regions and whether memory drops after the simulator warning command. A successful command alone doesn't prove delivery to RydAR; a drop alone doesn't prove an upper bound.

## iPhone estimate, not a hardware measurement

The deployment target is iOS 17.0; iPhone XR and SE (2nd generation) are among the supported 3 GB models. Apple [describes per-process and system-pressure jetsam](https://developer.apple.com/documentation/xcode/identifying-high-memory-use-with-jetsam-event-reports), but doesn't publish a fixed foreground threshold per model. For scale, community tests report [1,792 MB for XR on iOS 12.1](https://stackoverflow.com/questions/5887248/ios-app-maximum-memory-budget) and [about 1,384 MB for SE (3rd generation)](https://rorklab.net/en/articles/rork-dev/rork-jetsam-event-report-memory-limit-design). Use the lower figure (roughly 1,320 MiB if MB is decimal) for comparison only, not a guaranteed minimum.

Use the Mac run as a map baseline proxy: round its first sample (68.85 MiB) up to 72 MiB, its +39.53 MiB/h slope up to 40 MiB/h, and its 149.71 MiB peak up to 150 MiB. Add **9 MiB** for the measured simulator camera-path peak increment, rounded up. This does not account for physical camera or preview memory, iPhone accelerator allocations, or concurrent device pressure. An illustrative **+100 MiB** on top of that would take the 8 h linear scenario to **501 MiB**; it isn't a measured overhead or an upper bound.

| Scenario | 2 h calculation | 8 h calculation |
| --- | ---: | ---: |
| Map plateaus at the observed peak | 150 + 9 = **159 MiB** | 150 + 9 = **159 MiB**, if the plateau holds |
| Map keeps growing at the pessimistic early linear rate | 72 + (2 × 40) + 9 = **161 MiB** | 72 + (8 × 40) + 9 = **401 MiB** |

These scenarios leave headroom against the community figure, but neither gives a release guarantee. On a small supported iPhone, measure the camera-on drive with Allocations and periodic [`os_proc_available_memory()`](https://developer.apple.com/documentation/os/os_proc_available_memory) readings. Include foreground/background transitions and route movement. Check the device's jetsam reports if the trip terminates. Extend the run if headroom keeps shrinking or if claiming two-hour device endurance.

## Reproduce

Use the unsigned [temporary memory workflow](../../.github/workflows/conrad-temp-macos-memory.yml) on a `conrad/` branch. Use a dedicated hosted runner. The budget probe sets and reads back a fatal 64 MiB task limit on a throwaway child, touches 128 MiB, and checks for SIGKILL before claiming the app's native 400 MiB limit is effective. The fallback samples `proc_pid_rusage(RUSAGE_INFO_V4)` once per second and SIGKILLs the app if a sample reaches 400 MiB. It isn't a hard kernel cap or a simulation of device-wide pressure. Lifetime peak from the kernel is reported separately and includes app startup.

```sh
# Set REF to the branch containing these workflows, e.g. conrad/integration after merge.
gh workflow run conrad-temp-macos-memory.yml --ref "$REF" -f mode=budget
gh workflow run conrad-temp-macos-memory.yml --ref "$REF" -f mode=control
gh workflow run conrad-temp-macos-memory.yml --ref "$REF" -f mode=instruments
gh workflow run conrad-temp-ws24-camera.yml --ref "$REF"
gh run download 46636202490 -n ws24-budget
gh run download 46636213451 -n ws24-control
gh run download 46620016801 -n ws24-instruments
gh run download 46620425933 -n ws24-camera-memory
gh run download 46585155546 -n soak-2h
rg -n 'IPHONEOS_DEPLOYMENT_TARGET' ios/RydAR.xcodeproj/project.pbxproj
```

```sh
python3 - <<'PY'
import pathlib, re
rows = []
for line in pathlib.Path("camera-memory-results.txt").read_text().splitlines():
    fields = dict(re.findall(r"(\w+)=([\d.]+)", line))
    rows.append({key: float(value) for key, value in fields.items()})
first, last = rows[0], rows[-1]
mib = 2**20
print("peak MiB", last["process_peak_bytes"] / mib)
print("peak increment MiB", (last["process_peak_bytes"] - first["baseline_bytes"]) / mib)
print("end MiB", last["current_bytes"] / mib)
print("steady-state change MiB", (last["current_bytes"] - first["current_bytes"]) / mib)
print("predictions/s", last["frames"] / last["elapsed"])
PY
```

Use the [WS23-C sample and slope commands](../maintainers/release-soak-v2.md#mac-multi-state-diagnostic) for the local map figures; its [report](ios-system-behavior.md#ws23-c-release-soak-and-matrix) records the allocation and leak observations. For Old Wire, read the downloaded `process-summary.json` and screenshot. For WS24, compare the budget `process-summary.json` (including the warning windows and same-PID check) against `ui-summary.json`, playback evidence, and the host and simulator memory log exports. The Instruments artifact contains exported summaries only, not raw traces.
