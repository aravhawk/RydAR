# Mac checklist: what only Arav's hands can do

WS19 ran everything else on a real Mac (Xcode 27.2, iOS 27.2 simulators, Apple silicon): unit tests, UI drives, Core ML on the Neural Engine, unsigned Release archive, MPS training, the labeling tool in two browser engines. Numbers and commands: `docs/results/real-mac.md`. What is left needs a real phone, your Apple account or your car. Each line says how.

[WS18 hosted CI results](../results/hosted-macos.md) list the simulator/runtime matrix, unsigned size, and UI scenarios still unverified. To run just the unit suite on a Mac, open `ios/RydAR.xcodeproj`, select scheme `RydAR` and an iPhone simulator, and press Cmd-U.

## Mute simulator audio

Before any simulator job on the shared Mac, start
[simmute](../../tools/mac/simmute/README.md) as the first step and leave it
running through the job. Do not start simulators until the Mac owner has
granted System Audio Recording to the launcher and selective muting is
verified on that Mac. Keep the app's speech and warnings enabled.

## Real phone drive (hardware and sensors)

- **GPS on a real road:** noise, drift, tunnels, signal loss. Install on the phone (Xcode, select the iPhone, Run), drive N Old Wire Rd or Haden Rd, Benton County (`fixtures/README.md`), have a passenger watch the screen. Expect the lines in `fixtures/old-wire-approach.expect.json` and README's Haden list, then check the Review screen.
- **Haptics:** the two taps before a warning. Only a real iPhone has a Taptic Engine; feel it on the same drive.
- **Audio through the car:** connect the car (Bluetooth or cable), start a trip, check the warning comes out of the car speakers and Maps keeps its volume.
- **Camera on a real road:** turn the camera check on, mount the phone, drive one paved and one unpaved road, read the Paved/Unpaved label on the drive screen. The simulator has no camera; the Mac only proved the model runs and matches its reference.
- **Thermal and battery:** 30 minute trip with the camera on, Xcode → Debug → Gauges (or Settings → Battery), note the battery percentage and whether the phone gets hot.
- **Device numbers for launch, memory, CPU, energy:** Xcode → Product → Profile → App Launch, Allocations, Time Profiler on the oldest iPhone you own. Everything WS19 measured is simulator-on-Mac and not an iPhone number.
- **Low Power Mode and Precise Location off:** Settings → Battery → Low Power Mode, then Settings → Privacy → Location Services → RydAR → Precise Location off. Start a trip each time and read the notice on the drive screen.
- **Interruptions:** during a spoken warning ask Siri something, then call the phone from another phone. Expect the "Audio interrupted." banner with the words. `simctl` cannot place calls.
- **Background and lock for an hour:** start a trip, lock the phone, drive; check the trip keeps running and the Lock Screen Live Activity updates (Dynamic Island iPhone).
- **Voice quality:** Settings → Accessibility → Spoken Content → Voices, download an Enhanced voice, listen to one warning.

## Known simulator limitations to retest on a phone

These three cases remained red in [hosted run 46495689447](https://github.com/aravhawk/rydar/actions/runs/46495689447); both largest-text screenshot matrices and Haden passed in that run.

- **First-launch Continue:** The automated tire tap likely missed. On a clean iPhone, select km/h, choose “Not sure,” check that Continue enables, then finish onboarding and verify Settings → Use metric after relaunch.
- **Oklahoma grouped cue:** The simulator spoke a grouped 15 mph warning, more conservative than the separate 15 and 16 mph reference. Download the pack and, with a passenger observing, check warning timing, speed and spoken range on comparable nearby bends. PR #33 did not change group membership and was not in this run.
- **Study consent:** The switch was at the viewport edge when the simulator test missed consent on one run. In a study-enabled build, scroll it fully into view and check that enabling it opens consent.

## Your Apple account and certificates

- **Signing and device install:** team XLR6H6DKHH and automatic signing are in the project. Xcode → select your iPhone → Run. No certificate or profile is in the repo.
- **App Store Connect upload:** Product → Archive → Distribute App → App Store Connect. WS19 only built an unsigned archive.
- **App thinning and real download size:** after the upload, App Store Connect → TestFlight → the build → size per device. The unsigned proxy is in `docs/results/real-mac.md`; add `us.rydu` (about 130 MB, not in git) to the bundle first if the offline-US flag ships, because it is not in the measured archive.
- **TestFlight on a clean phone:** install from TestFlight, open once, check onboarding and every first-launch prompt.

## WS23-B1 installed upgrade and setup

Use your own fresh booted simulator (`SIM_UDID`); the upgrade runner refuses a simulator with an existing RydAR install. Use the working tree containing the WS23-B1 tests. With other runs on the same Mac, isolate the port and derived data as shown.

```bash
RYDAR_AGENT_PORT=28765 RYDAR_PACKS_PORT=28766 \
  bash tools/ci/run_installed_upgrade.sh "$SIM_UDID"

export RYDAR_AGENT_PORT=28765 RYDAR_PACKS_PORT=28766
export RYDAR_DERIVED_DATA="$PWD/build/dd-ws23b1"
TAG=units bash tools/ci/run_ui_tests.sh "$SIM_UDID" units -parallel-testing-enabled NO \
  -only-testing:RydARTests/LocalizationTests -only-testing:RydARTests/UnitDefaultsTests \
  -only-testing:RydARUITests/ModesAndSettingsUITests/testSpanishInterface \
  -only-testing:RydARUITests/DriveUnitsUITests
TAG=first-launch bash tools/ci/run_ui_tests.sh "$SIM_UDID" first-launch -parallel-testing-enabled NO \
  -only-testing:RydARUITests/FirstLaunchUITests -only-testing:RydARUITests/SettingsResetAndTeenLockUITests
TAG=offline bash tools/ci/run_ui_tests.sh "$SIM_UDID" offline -parallel-testing-enabled NO \
  -only-testing:RydARUITests/OfflineCoverageUITests
TAG=matrix bash tools/ci/run_ui_tests.sh "$SIM_UDID" matrix-smoke -parallel-testing-enabled NO \
  -only-testing:RydARUITests/FirstLaunchUITests/testFirstLaunchOnboardingThroughHome \
  -only-testing:RydARUITests/ModesAndSettingsUITests/testSpanishInterface
```

Find the upgrade bundle/sandbox snapshots under `build/ws18/upgrade`, the XCTest logs and result bundles under `build`, and screenshots and warning diagnostics under `build/ws18`. The [hosted readiness workflow](https://github.com/aravhawk/RydAR/blob/conrad/integration/.github/workflows/conrad-temp-ios-readiness.yml) records the actual iOS runtime for each matrix entry. The [results](../results/ios-system-behavior.md#ws23-b1-installed-upgrade-setup-units-and-offline-coverage) distinguish observed passes from queued work.
