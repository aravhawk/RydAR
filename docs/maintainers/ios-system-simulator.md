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

Hosted CI runs the same selection in **UI (system)** in [conrad-temp-macos-ui.yml](../../.github/workflows/conrad-temp-macos-ui.yml). Download `ui-system` for the summary and per-route JSON, and `ui-system-xcresult` for test activities and attachments. The regular hosted workflow also runs unit tests on its OS/device matrix.

The background tests read host-agent fix events **before** activating the app again. A curve event means RydAR asked its speech prompt to speak; it doesn't mean the simulator emitted audible sound. The teen case pulls down SpringBoard's Cover Sheet as a Lock Screen approximation; that doesn't put the simulator through a physical lock or sleep cycle. The ActivityKit unit test queries the simulator app's ActivityKit state, not how the card renders.

The two tunnel segments in [fixtures/system](../../fixtures/system) are slices of the Arkansas approach. Replaying both as one concatenated GPX won't simulate a tunnel: the host player flattens points and ignores GPX timestamps. The UI test explicitly stops simulator location between the entry and exit. The unit test delivers `CLLocation` objects through the real delegate to test coarse jitter and stale timestamps, which `simctl location` cannot set.

See the [system behavior results](../results/ios-system-behavior.md) for measured outcomes and limits.
