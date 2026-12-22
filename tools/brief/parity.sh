#!/bin/bash
# v2 alert parity gate for the v3 product loop.
#
# Builds tools/replay twice, once from a reference commit (default: a9086bf, RydAR 2.0.1 build 9) and once
# from the working tree, then drives the same inputs through each build's own TripEngine against the store
# the app ships (Arkansas SQLite inside the Arkansas outline, us.rydu elsewhere) and compares every spoken
# warning byte for byte: drive, fix index, exact line and the curves it covered.
#
#   bash tools/brief/parity.sh                 # GPX fixtures only (about a minute after the builds)
#   bash tools/brief/parity.sh --full          # plus 1,000 seeded curves x 4 speeds with 3 m GPS jitter
#   REF=main bash tools/brief/parity.sh        # another reference
#
# Needs Swift 6 on Linux or macOS, and ios/RydAR/us.rydu (bash tools/ci/fetch_us_rydu.sh).
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT=$PWD
REF=${REF:-a9086bf}
WORK=${WORK:-$ROOT/build/parity}
FULL=0
[[ "${1:-}" == "--full" ]] && FULL=1
[[ -f ios/RydAR/us.rydu ]] || { echo "ios/RydAR/us.rydu missing: run bash tools/ci/fetch_us_rydu.sh" >&2; exit 2; }
mkdir -p "$WORK"

if [[ ! -d "$WORK/ref" ]]; then
  git worktree add --detach "$WORK/ref" "$REF" >/dev/null
fi
# The reference tree's harness predates the StateDirectory symlink; add it there so it builds. This only
# touches the scratch worktree, and only the harness, never ios/.
for d in Sources/Replay Sources/RydAR; do
  [[ -e "$WORK/ref/tools/replay/$d/StateDirectory.swift" ]] || ln -s ../../../../ios/RydAR/StateDirectory.swift "$WORK/ref/tools/replay/$d/StateDirectory.swift"
done
ln -sf "$ROOT/ios/RydAR/us.rydu" "$WORK/ref/ios/RydAR/us.rydu"

build() { (cd "$1/tools/replay" && swift build -c release --scratch-path "$2" 2>&1 | tail -1); }
build "$WORK/ref" "$WORK/build-ref"
build "$ROOT" "$WORK/build-head"

run() {
  local tree=$1 bin=$2 tag=$3
  local ship=(--old "$tree/ios/RydAR/curves.sqlite" --rydu "$ROOT/ios/RydAR/us.rydu"
              --arkansas-legacy "$tree/ios/RydAR/curves.sqlite" --arkansas-outline "$tree/ios/RydAR/ArkansasCounties.json")
  (cd "$ROOT" && "$bin" gpx "${ship[@]}" --scratch "$WORK/scratch-$tag" --warnings "$WORK/$tag-gpx.jsonl" \
      --out "$WORK/$tag-gpx.json" fixtures/*.gpx fixtures/synthetic/*.gpx fixtures/system/*.gpx >/dev/null)
  if [[ $FULL == 1 ]]; then
    [[ -f "$WORK/samples.tsv" ]] || "$bin" sample --old "$tree/ios/RydAR/curves.sqlite" --seed 1 --count 1000 --out "$WORK/samples.tsv" >/dev/null
    "$bin" synth "${ship[@]}" --samples "$WORK/samples.tsv" --count 1000 --seed 1 --jitter 3 \
      --scratch "$WORK/scratch-$tag" --warnings "$WORK/$tag-synth.jsonl" --out "$WORK/$tag-synth.json" >/dev/null
  fi
}
run "$WORK/ref" "$WORK/build-ref/release/replay" ref
run "$ROOT" "$WORK/build-head/release/replay" head

status=0
for kind in gpx $([[ $FULL == 1 ]] && echo synth); do
  a="$WORK/ref-$kind.jsonl"; b="$WORK/head-$kind.jsonl"
  lines=$(wc -l < "$a" | tr -d ' ')
  if cmp -s "$a" "$b"; then
    echo "$kind: IDENTICAL, $lines spoken warnings, sha256 $(sha256sum "$a" | cut -c1-16)"
  else
    echo "$kind: DIFFERENT"; diff "$a" "$b" | head -20; status=1
  fi
done

# The files the live alert path is built from must be unchanged from the reference.
alert_files=(TripEngine Screening SpokenCopy SpeechPrompt AlertAudio CurveHaptic SharpTurn EngineContext Personalization
             OnsetNet SurfaceFusion DashVision DashCamera PassLog WarningStyle DriveNotices CrossingGuard Tread StudyModel
             PowerPolicy SQLiteCurveStore RydUStore RydUCodec CompactCurveStore CoverageRegion ArkansasCoverage DriveScreen
             DriveAccessibility DriveLiveActivity UITestSupport)
paths=()
for f in "${alert_files[@]}"; do paths+=("ios/RydAR/$f.swift"); done
paths+=(ios/RydAR/curves.sqlite ios/RydAR/curves.rydc ios/RydAR/ArkansasCounties.json ios/RydAR/RoadSurface.mlpackage
        ios/RydAR/RoadSurfaceV2.mlpackage ios/DashModels ios/RydAR/Info.plist ios/RydAR/RydAR.entitlements
        ios/RydAR/PrivacyInfo.xcprivacy tools/ci/fetch_us_rydu.sh)
changed=$(git diff --name-only "$REF" -- "${paths[@]}")
# The Xcode project may differ only in its version numbers (MARKETING_VERSION, CURRENT_PROJECT_VERSION).
project=ios/RydAR.xcodeproj/project.pbxproj
strip_versions() { grep -v -E '^[[:space:]]*(MARKETING_VERSION|CURRENT_PROJECT_VERSION) = ' ; }
if ! diff -q <(git show "$REF:$project" | strip_versions) <(strip_versions < "$project") >/dev/null; then
  changed+=$'\n'"$project (beyond version numbers)"
fi
if [[ -n "$(git diff --name-only "$REF" -- ios/RydAR.xcodeproj ':!'"$project")" ]]; then
  changed+=$'\n'"ios/RydAR.xcodeproj (shared schemes or workspace)"
fi
changed=$(sed '/^$/d' <<<"$changed")
if [[ -z "$changed" ]]; then
  echo "alert-path sources and data: $((${#paths[@]} + 1)) paths unchanged since $REF (Xcode project: version numbers only)"
else
  echo "alert-path sources changed since $REF:"; echo "$changed"; status=1
fi
exit $status
