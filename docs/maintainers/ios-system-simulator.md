# Run the iOS drive system checks

These are simulator checks. They neither sign nor deploy the app. Use a dedicated simulator: the tests change its app permissions and location, and the camera case needs a fresh installation with no camera decision. Don't run other tests against the same simulator or the host-agent port at the same time.

## Reproduce

From the repository root on a Mac with Xcode and an iPhone simulator:

```sh
UDID=<dedicated-simulator-udid>
xcrun simctl bootstatus "$UDID" -b
python3 tools/ci/make_test_assets.py --rydu ios/RydAR/us.rydu
bash tools/ci/run_ui_tests.sh "$UDID" ui-system -parallel-testing-enabled NO -jobs 2 \
  -only-testing:RydARTests/DriveSystemBehaviorTests \
  -only-testing:RydARTests/AlertAudioTests \
  -only-testing:RydARTests/PowerPolicyTests \
  -only-testing:RydARUITests/BackgroundDriveUITests \
  -only-testing:RydARUITests/DrivePermissionUITests \
  -only-testing:RydARUITests/DriveGPSFaultUITests \
  -only-testing:RydARUITests/AudioAndLifecycleUITests/testAudioUnavailableShowsABannerWithTheWarningWords \
  -only-testing:RydARUITests/AudioAndLifecycleUITests/testInterruptionAndRouteLossDoNotEndTheTrip
xcrun xcresulttool get test-results summary --path build/ui-system.xcresult --compact
grep 'WS23-B2' build/ui-system.log
xcrun simctl shutdown "$UDID"
rm -rf build/dd
```

Hosted CI runs the same selection in **UI (system)** in [conrad-temp-macos-ui.yml](https://github.com/aravhawk/RydAR/blob/ee253adf282713cb294a37be9b44b5df0723e503/.github/workflows/conrad-temp-macos-ui.yml). Download `ui-system` for the summary and per-route JSON, and `ui-system-xcresult` for test activities and attachments. The regular hosted workflow also runs unit tests on its OS/device matrix.

The background tests read host-agent fix events **before** activating the app again. A curve event means RydAR asked its speech prompt to speak; it doesn't mean the simulator emitted audible sound. The teen case pulls down SpringBoard's Cover Sheet as a Lock Screen approximation; that doesn't put the simulator through a physical lock or sleep cycle. The ActivityKit unit test queries the simulator app's ActivityKit state, not how the card renders.

Once WS23-A's corpus generator is in the checkout, run `python3 tools/replay/corpus_routes.py --gpx-only --out build/ws18` before the suite to enable the optional Alaska, Hawaii, and Oklahoma cases. Before integration, run the same command at WS23-A commit `925e39c` and set `--out` to the absolute `build/ws18` path of the system test checkout. These cases start in Arkansas to satisfy the production start gate, then switch Core Location to the corpus trace while already backgrounded. They measure moving fix delivery, not coverage or warnings on those roads.

The two tunnel segments in [fixtures/system](../../fixtures/system) are slices of the Arkansas approach. Replaying both as one concatenated GPX won't simulate a tunnel: the host player flattens points and ignores GPX timestamps. The UI test explicitly stops simulator location between the entry and exit. The unit test delivers `CLLocation` objects through the real delegate to test coarse jitter and stale timestamps, which `simctl location` cannot set.

See the [system behavior results](../results/ios-system-behavior.md) for measured outcomes and limits.

## Replay gate (Linux)

Use Swift 6.2 and the SQLite development headers (for example `libsqlite3-dev` in `swift:6.2-jammy`). Build the two immutable revisions separately and feed them precisely the same GPX files:

```sh
scratch=$(mktemp -d)
git worktree add --detach "$scratch/base" e53002a
git worktree add --detach "$scratch/test" 6278a79
git worktree add --detach "$scratch/corpus" 925e39c
python3 "$scratch/corpus/tools/replay/corpus_routes.py" --gpx-only --out "$scratch/routes"
for version in base test; do
  mkdir -p "$scratch/$version-json"
  (
    cd "$scratch/$version"
    swift build --package-path tools/replay --scratch-path "$scratch/$version-build" -c release --jobs 2
    for route in "$scratch/test"/fixtures/*.gpx "$scratch/test"/fixtures/synthetic/*.gpx \
      "$scratch/test"/fixtures/system/*.gpx "$scratch/routes"/gpx/*.gpx; do
      "$scratch/$version-build/release/replay" trace --old ios/RydAR/curves.sqlite \
        --spacing 10 --speed 12 "$route" --out "$scratch/$version-json/$(basename "$route").json"
    done
  )
done
diff -r "$scratch/base-json" "$scratch/test-json"
git diff --exit-code e53002a 6278a79 -- ios/RydAR ios/RydARLiveActivity ios/Shared ios/RydAR.xcodeproj tools/replay
```
