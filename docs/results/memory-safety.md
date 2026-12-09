# Release memory safety

**Real-phone memory check still needed: yes.** The two-hour simulator trips survived, but the Mac's sampled guard is not iOS jetsam, and the tests don't measure headroom with physical camera capture, preview, MapKit and background transitions running together.

All footprints use MiB (2²⁰ bytes). Process memory is not installed RAM. Simulator process peaks describe the tested workload on macOS, not how much memory iOS will let the app use.

| Test | Workload | Budget | Peak physical footprint | End state | Run | Caveats |
| --- | --- | --- | --- | --- | --- | --- |
| Mac simulator Release | Multi-state drive with map | None enforced | 149.71 MiB | Trip active at 2 h | [WS23-C archived samples](ws23-c-soak/process.csv) | Host pressure changed during the run. A model was mapped, but live camera predictions weren't validated. |
| Hosted simulator Release | Old Wire Road loop, map on, camera off | Reporting threshold only | 110.50 MiB sampled | Trip unpaused at 2 h, but the end screenshot showed GPS warnings paused | [46585155546](https://github.com/aravhawk/rydar/actions/runs/46585155546) | The test failed the sampling assertion: 14 of 241 samples timed out. |
| Hosted simulator Release control | Diverse corpus drive, map on, camera off | None enforced | 335.32 MiB lifetime; 334.83 MiB sampled | Same PID, unpaused foreground trip and map at 2 h; ended at 324.66 MiB | [46636213451](https://github.com/aravhawk/rydar/actions/runs/46636213451) | No injected memory warnings. |
| Hosted simulator Release budget | Matched diverse corpus drive; simulated memory warnings at 60 and 90 min | 400 MiB sampled SIGKILL guard; no native cap | 300.85 MiB lifetime; 300.66 MiB sampled | Same PID, unpaused foreground trip and map at 2 h; ended at 235.98 MiB | [46636202490](https://github.com/aravhawk/rydar/actions/runs/46636202490) | No guard trip or jetsam kill during the drive. The end screenshot showed GPS warnings paused, so this isn't continuous warning-delivery evidence. |
| Hosted simulator Release Instruments | Aborted during the first segment of the budget workload | None enforced | 111.60 MiB kernel lifetime peak in the partial run | No trace; `xctrace` rejected the simulator process on every attempt: `Cannot find process for provided pid: 17344` | [46620016801](https://github.com/aravhawk/rydar/actions/runs/46620016801) | Post-release: get allocation and VM attribution. The partial process sample is not Instruments data. |
| Hosted simulator Release camera | RoadSurfaceV2; 5,000 synthetic 1,280×720 BGRA inputs through the production crop and Vision request path | None enforced | 47.52 MiB process peak, +8.28 MiB versus baseline | Passed; 45.18 MiB at frame 5,000, down 0.28 MiB since frame 500 | [46620425933](https://github.com/aravhawk/rydar/actions/runs/46620425933) | 5 Hz target, 2.82 frames/s achieved; simulator uses the default compute policy, with no iPhone ANE. No hardware capture or preview; not an upper bound for device memory. |

## What the map evidence shows

Both jobs captured 7,201 process samples and played all 12 segments. The native `memorystatus_control(SET_JETSAM_TASK_LIMIT)` call returned `Invalid argument` for both the app and the throwaway 64 MiB overrun probe. Readback wasn't reached and the probe exited 0 rather than being killed. The 400 MiB fallback watched physical footprint every second (largest sample gap 2.49 s) and would SIGKILL RydAR if a sample reached the limit; the threshold was never crossed, even in the kernel lifetime peak. One PID survived with the foreground map visible and the Pause control available. This rules out a kill/relaunch during the measured drive, not all native iPhone jetsam scenarios.

| Elapsed time | Control slope (95% CI), MiB/h | Budget slope (95% CI), MiB/h |
| --- | ---: | ---: |
| 0–30 min | +387.6 [285.9, 489.3] | +392.4 [292.0, 492.9] |
| 30–60 min | +54.4 [34.0, 74.8] | +53.7 [34.3, 73.0] |
| 60–90 min | +68.2 [61.4, 74.9] | +36.7 [−12.5, 85.9] |
| 90–120 min | −3.0 [−22.7, 16.7] | +252.7 [201.1, 304.2] |
| Last hour | +26.1 [9.9, 42.3] | +95.3 [53.8, 136.9] |
| 5–120 min | +79.2 [43.7, 114.6] | −23.6 [−74.3, 27.0] |

These are descriptive least-squares trends on every 30th sample, with Newey–West 95% intervals (Bartlett weights, 20 lags). They describe variation within each run, not between devices or runs. Budget trends span forced resets; the last half-hour is rapid rewarming, not a steady leak rate. The untreated control grew quickly at startup, grew more slowly through 90 min, then was statistically flat in the last half-hour while revisiting early segments. The full final hour was still rising. This does not establish a bound on a route that keeps entering new regions.

| Warning time | Budget before → after → 5 min later, MiB | Immediate change | Matched control immediate change |
| --- | ---: | ---: | ---: |
| 60 min | 300.63 → 140.09 → 141.94 | −160.54 MiB | 0.00 MiB |
| 90 min | 169.80 → 138.57 → 142.44 | −31.23 MiB | +0.05 MiB |

The simulator helper successfully called `SimDevice.simulateMemoryWarning` both times and the **app process footprint** dropped at both times without changing PID. Neither the app nor the available logs confirm a UIKit callback in RydAR; the simulator log query timed out. This supports pressure-triggered reclamation, not verified notification delivery.

The Mac simulator's slope went from +39.53 MiB/h after warm-up to +5.53 MiB/h over its final 30 min. VectorKit polygon groups and GeoServices vector tiles grew, while named Core ML and audio allocations were flat and both leak snapshots showed 58 blocks totaling 1,856 bytes. That makes MapKit the leading explanation, but slowing isn't a plateau and the Mac was under memory pressure. The available Old Wire samples were flat (−0.065 MiB/h), but an already-seen road doesn't exercise changing map tiles and the test missed samples.

**A bounded MapKit cache is plausible, not proven.** The drive glance map has a single user marker and no app-managed collection of map tiles, overlays or annotations ([implementation](../../ios/RydAR/ScreenComponents.swift)). The pressure-timed drops, flat final control window and older VectorKit/GeoServices observations support that explanation. The hosted arms captured aggregate footprint only; there are no start/mid/end `VM_ALLOCATE`, `MALLOC`, IOSurface or CG image categories, and Instruments couldn't attach. No app-memory fix is justified by this evidence. Full allocation attribution and confirmation of warning delivery are post-release.

## iPhone estimate, not a hardware measurement

The deployment target is iOS 17.0; iPhone XR and SE (2nd generation) are among the supported 3 GB models. Apple [describes per-process and system-pressure jetsam](https://developer.apple.com/documentation/xcode/identifying-high-memory-use-with-jetsam-event-reports), but doesn't publish a fixed foreground threshold per model. For scale, community tests report [1,792 MB for XR on iOS 12.1](https://stackoverflow.com/questions/5887248/ios-app-maximum-memory-budget) and [about 1,384 MB for SE (3rd generation)](https://rorklab.net/en/articles/rork-dev/rork-jetsam-event-report-memory-limit-design). Use the lower figure (roughly 1,320 MiB if MB is decimal) for comparison only, not a guaranteed minimum.

Use the untreated hosted lifetime peak (335.32 MiB, rounded up to 336), rather than the lower Mac peak, as the two-hour map-on proxy. Add **9 MiB** for the measured simulator camera-path peak increment, rounded up. For a pessimistic linear continuation after two hours, use **115 MiB/h**, the rounded-up upper endpoint of the untreated control's post-warm-up slope interval. This is a scenario, not a predictive bound. It does not account for physical camera and preview memory, iPhone accelerator allocations, or concurrent device pressure.

| Scenario | 2 h calculation | 8 h calculation |
| --- | ---: | ---: |
| Map plateaus at the observed peak | 336 + 9 = **345 MiB** | 336 + 9 = **345 MiB**, if the plateau holds |
| Untreated map footprint keeps growing linearly | 336 + 9 = **345 MiB** | 336 + (6 × 115) + 9 = **1,035 MiB** |

The eight-hour linear scenario leaves roughly 285 MiB against the ~1.3 GiB community comparison, before unmeasured hardware cost. Neither scenario gives a release guarantee. On a small supported iPhone, measure the camera-on drive with Allocations and periodic [`os_proc_available_memory()`](https://developer.apple.com/documentation/os/os_proc_available_memory) readings. Include foreground/background transitions and route movement. Check the device's jetsam reports if the trip terminates. Extend the run if headroom keeps shrinking or if claiming two-hour device endurance.

## Reproduce

Use the unsigned [temporary memory workflow](https://github.com/aravhawk/RydAR/blob/ee253adf282713cb294a37be9b44b5df0723e503/.github/workflows/conrad-temp-macos-memory.yml) on a `conrad/` branch. Use a dedicated hosted runner. The budget probe sets and reads back a fatal 64 MiB task limit on a throwaway child, touches 128 MiB, and checks for SIGKILL before claiming the app's native 400 MiB limit is effective. The fallback samples `proc_pid_rusage(RUSAGE_INFO_V4)` once per second and SIGKILLs the app if a sample reaches 400 MiB. It isn't a hard kernel cap or a simulation of device-wide pressure. Lifetime peak from the kernel is reported separately and includes app startup.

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

Use the [WS23-C sample and slope commands](../maintainers/release-soak-v2.md#mac-multi-state-diagnostic) for the local map figures; its [report](ios-system-behavior.md#ws23-c-release-soak-and-matrix) records the allocation and leak observations. For WS24, substitute the paths to the two downloaded process CSVs:

```sh
PYTHONPATH=tools/ci python3 - "$CONTROL_CSV" "$BUDGET_CSV" <<'PY'
import csv, statistics, sys
from corpus_soak import trend

for path in sys.argv[1:]:
    with open(path) as stream:
        raw = [(float(r["elapsed_s"]), int(r["physical_footprint_bytes"]) / 2**20)
               for r in csv.DictReader(stream)]
    print(path)
    for start, end in [(0, 1800), (1800, 3600), (3600, 5400), (5400, 7200),
                       (3600, 7200), (300, 7200)]:
        rows = [(i, t, 0, mib) for i, (t, mib) in enumerate(raw)
                if i % 30 == 0 and start <= i <= end]
        print(start, end, trend(rows, start))
    for tick in (3600, 5400):
        at = raw[tick][0]
        before, after, later = (
            statistics.median(mib for t, mib in raw if low <= t - at <= high)
            for low, high in [(-30, 0), (5, 35), (270, 330)]
        )
        print(tick, before, after, later, "immediate change", after - before)
PY
```

Check `process-summary.json`, `ui-summary.json`, `playback.log`, the memory logs, and the end screenshot in the same artifact for the lifetime peak, PID, route, and foreground-trip evidence. For Old Wire, inspect that run's `process-summary.json` and screenshot. The Instruments artifact contains the failed attachment diagnostics, not raw traces.
