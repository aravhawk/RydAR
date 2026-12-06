#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT="$PWD"
UDID="${1:?fresh, booted simulator UDID}"
BUNDLE=org.rydar.app
V1=241319b1bd458b48d069cef4b1838b73f6ea6f5f
OUT="$ROOT/build/ws18/upgrade"
mkdir -p "$OUT"

xcrun simctl bootstatus "$UDID" -b
if xcrun simctl get_app_container "$UDID" "$BUNDLE" >/dev/null 2>&1; then
    echo "Use a fresh simulator with no RydAR install; nothing was removed." >&2
    exit 1
fi

git cat-file -e "$V1^{commit}" 2>/dev/null || git fetch --no-tags --depth=1 origin "$V1"
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/rydar-upgrade.XXXXXX")"
trap 'git worktree remove --force "$SCRATCH/v1" 2>/dev/null || true; rm -rf "$SCRATCH"' EXIT
git worktree add --detach "$SCRATCH/v1" "$V1"
cp tools/ci/upgrade/V1SandboxSeedTests.swift "$SCRATCH/v1/ios/RydARTests/"
cp fixtures/old-wire-approach.gpx "$SCRATCH/v1/ios/RydARTests/"
python3 - "$SCRATCH/v1/ios/RydARTests/TripEngineTests.swift" <<'PY'
from pathlib import Path
import sys

test = Path(sys.argv[1])
test.write_text("import CoreLocation\n" + test.read_text())
PY
rm -rf build/upgrade-v1.xcresult
printf 'simulator=%s\nv1=%s\nv2=%s\n' "$UDID" "$V1" "$(git rev-parse HEAD)" | tee "$OUT/sources.txt"

xcodebuild test -project "$SCRATCH/v1/ios/RydAR.xcodeproj" -scheme RydAR -destination "id=$UDID" \
    -derivedDataPath "$SCRATCH/dd-v1" -resultBundlePath "$ROOT/build/upgrade-v1.xcresult" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
    -parallel-testing-enabled NO -only-testing:RydARTests/V1SandboxSeedTests \
    2>&1 | tee "$OUT/v1.log" | tail -n 80
grep -Eq 'testCreateHistoryInV1AppContainer.*passed' "$OUT/v1.log"
xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
python3 tools/ci/upgrade/snapshot.py capture "$UDID" "$OUT/before.json"
python3 tools/ci/upgrade/snapshot.py validate-seed "$OUT/before.json"

TEST_RUNNER_RYDAR_INSTALLED_UPGRADE=1 TAG=upgrade RYDAR_DERIVED_DATA="$SCRATCH/dd-v2" \
    bash tools/ci/run_ui_tests.sh "$UDID" upgrade-v2 -parallel-testing-enabled NO \
    -only-testing:RydARUITests/InstalledUpgradeUITests MARKETING_VERSION=2.0.0 CURRENT_PROJECT_VERSION=6
grep -Eq 'testOpensV1DataWithoutReonboardingAndStartsATrip.*passed' build/upgrade-v2.log
xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
python3 tools/ci/upgrade/snapshot.py capture "$UDID" "$OUT/after.json"
python3 tools/ci/upgrade/snapshot.py compare "$OUT/before.json" "$OUT/after.json"
