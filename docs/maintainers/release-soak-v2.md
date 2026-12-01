# Reproduce the Release simulator soak

This is an unsigned simulator test. It does not measure an iPhone's battery, heat, physical camera, radios, haptics or actual audible warnings. Use a dedicated simulator because playback and permissions are changed.

## Repository soak (hosted workload)

The manual `soak-2h` job in [conrad-temp-macos-ui.yml](../../.github/workflows/conrad-temp-macos-ui.yml) repeats Old Wire Road. It uses `vmmap -summary`, `ps` and `lsof` to capture the simulator process. The hosted job's route and sampler differ from the Mac run below.

```sh
UDID=<dedicated-simulator-id>
xcrun simctl bootstatus "$UDID" -b
export RYDAR_SOAK_SECONDS=7200 OUT_DIR=build/ws18 TAG=soak-2h
python3 tools/ci/simulator_soak.py route --seconds "$RYDAR_SOAK_SECONDS" \
  --source fixtures/old-wire-approach.gpx --out "$OUT_DIR/gpx/soak-2h.gpx"
caffeinate -i bash tools/ci/run_ui_tests.sh "$UDID" soak-2h \
  -configuration Release ENABLE_TESTABILITY=YES -parallel-testing-enabled NO \
  -test-timeouts-enabled NO -only-testing:RydARUITests/ReleaseSoakUITests
xcrun xcresulttool get test-results summary --path build/soak-2h.xcresult --compact
xcrun simctl shutdown "$UDID"
```

## Mac multi-state diagnostic

The local Release trip began at the first Old Wire fixture waypoint, repeated that path in both directions, then followed synthetic connectors through Arkansas, Oklahoma and Missouri. It left the default Arkansas-only coverage unchanged. Waypoints and the full sample series are in the [soak evidence](../results/ws23-c-soak/). The waypoints are not navigation data.

```sh
# Start the driver trip in the foreground before issuing playback.
xcrun simctl location "$UDID" start --speed=19.107690 --interval=1 - \
  < docs/results/ws23-c-soak/waypoints.txt
vmmap -summary "$PID"
footprint -p "$PID"
heap -s "$PID"
leaks -quiet "$PID"
```

The local harness read `ri_phys_footprint` from `proc_pid_rusage` (RUSAGE_INFO_V0), read threads from `proc_pidinfo` (PROC_PIDTASKINFO), and counted file descriptors with PROC_PIDLISTFDS. The CPU column is the difference in user-plus-system CPU time per elapsed interval, as a percentage of one Mac core. These are simulator-process counters, not device limits. The local slope is least squares on samples from 300 seconds onward. The moving-block interval resamples fit residuals in 20-sample (10-minute) blocks; it describes variation within this run, not run-to-run or real-device uncertainty.

To reproduce the slope and peak from the saved evidence:

```sh
python3 - <<'PY'
import csv
import statistics
from pathlib import Path

with Path("docs/results/ws23-c-soak/process.csv").open() as file:
    rows = [(float(r["elapsed_s"]) / 3600, int(r["footprint_bytes"]) / 2**20)
            for r in csv.DictReader(file)]

def slope(window):
    xs, ys = zip(*window)
    x, y = statistics.mean(xs), statistics.mean(ys)
    return sum((a - x) * (b - y) for a, b in window) / sum((a - x) ** 2 for a in xs)

print("samples", len(rows), "peak MiB", max(m for _, m in rows))
print("post-warmup MiB/h", slope([r for r in rows if r[0] >= 300 / 3600]))
print("final 30 min MiB/h", slope([r for r in rows if r[0] >= rows[-1][0] - 0.5]))
PY
```

The Release warning probe is compiled out. The local trip lifetime result cannot establish the number of curve alerts requested or spoken. For a real phone, record Allocations for two hours on a mounted device and check warning audibility, map VM tags, memory behavior under device pressure, battery and temperature separately.
