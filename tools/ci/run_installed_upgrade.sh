#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT="$PWD"
UDID="${1:?fresh, booted simulator UDID}"
BUNDLE=org.rydar.app
V1=241319b1bd458b48d069cef4b1838b73f6ea6f5f
V2=21f3d9c3c0054894c1bd1e781113155de568ed90
V201=a9086bf556146c132175d6be822bd8a03828044c
case "${2:-v1}" in
    v1) SOURCE="$V1"; VERSION=1.0.0; BUILD=5 ;;
    v2) SOURCE="$V2"; VERSION=2.0.0; BUILD=7 ;;
    v201) SOURCE="$V201"; VERSION=2.0.1; BUILD=9 ;;
    *) echo "Expected v1, v2 or v201 as the second argument" >&2; exit 2 ;;
esac
OUT="$ROOT/build/ws18/upgrade"
mkdir -p "$OUT"

xcrun simctl bootstatus "$UDID" -b
if xcrun simctl get_app_container "$UDID" "$BUNDLE" >/dev/null 2>&1; then
    echo "Use a fresh simulator with no RydAR install; nothing was removed." >&2
    exit 1
fi

git cat-file -e "$SOURCE^{commit}" 2>/dev/null || git fetch --no-tags --depth=1 origin "$SOURCE"
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/rydar-upgrade.XXXXXX")"
trap 'git worktree remove --force "$SCRATCH/source" 2>/dev/null || true; rm -rf "$SCRATCH"' EXIT
git worktree add --detach "$SCRATCH/source" "$SOURCE"
cp tools/ci/upgrade/V1SandboxSeedTests.swift "$SCRATCH/source/ios/RydARTests/"
cp fixtures/old-wire-approach.gpx "$SCRATCH/source/ios/RydARTests/"
if [[ "$VERSION" != 1.0.0 ]]; then
    (cd "$SCRATCH/source" && bash tools/ci/fetch_us_rydu.sh)
    sed -i '' "s/\"1.0.0\"/\"$VERSION\"/" "$SCRATCH/source/ios/RydARTests/V1SandboxSeedTests.swift"
else
    python3 - "$SCRATCH/source/ios/RydARTests/TripEngineTests.swift" <<'PY'
from pathlib import Path
import sys

test = Path(sys.argv[1])
test.write_text("import CoreLocation\n" + test.read_text())
PY
fi
rm -rf build/upgrade-v1.xcresult
printf 'simulator=%s\nsource=%s (%s/%s)\ntarget=%s\n' "$UDID" "$SOURCE" "$VERSION" "$BUILD" "$(git rev-parse HEAD)" | tee "$OUT/sources.txt"

xcodebuild test -project "$SCRATCH/source/ios/RydAR.xcodeproj" -scheme RydAR -destination "id=$UDID" \
    -derivedDataPath "$SCRATCH/dd-v1" -resultBundlePath "$ROOT/build/upgrade-v1.xcresult" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
    -parallel-testing-enabled NO -only-testing:RydARTests/V1SandboxSeedTests \
    2>&1 | tee "$OUT/v1.log" | tail -n 80
grep -Eq 'testCreateHistoryInV1AppContainer.*passed' "$OUT/v1.log"
xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
python3 tools/ci/upgrade/snapshot.py capture "$UDID" "$OUT/before.json"
python3 tools/ci/upgrade/snapshot.py validate-seed "$OUT/before.json" "$VERSION" "$BUILD"

TEST_RUNNER_RYDAR_INSTALLED_UPGRADE=1 TAG=upgrade RYDAR_DERIVED_DATA="$SCRATCH/dd-v2" \
    bash tools/ci/run_ui_tests.sh "$UDID" upgrade-v2 -parallel-testing-enabled NO \
    -only-testing:RydARUITests/InstalledUpgradeUITests MARKETING_VERSION=3.0 CURRENT_PROJECT_VERSION=10
grep -Eq 'testOpensV1DataWithoutReonboardingAndStartsATrip.*passed' build/upgrade-v2.log
xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
python3 tools/ci/upgrade/snapshot.py capture "$UDID" "$OUT/after.json"
python3 tools/ci/upgrade/snapshot.py compare "$OUT/before.json" "$OUT/after.json" "$VERSION" "$BUILD"
