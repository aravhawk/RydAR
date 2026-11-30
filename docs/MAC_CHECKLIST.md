# Mac checklist: what still needs Arav's Mac or a real phone

WS18 ran builds and unit tests on six simulator and iOS combinations, a UI test target, simulated drives, screenshots, an
unsigned Release archive and Core ML numeric parity. See [hosted results and remaining UI failures](results/ws18-mac-ci.md) and
[WS19 real-Mac results](results/ws19-mac.md). This page lists what a simulator on a CI runner cannot decide.
Each item has the fastest way to do it.

## Sanity run (about 10 minutes)

1. `git checkout conrad/integration && open ios/RydAR.xcodeproj`, pick an iPhone simulator, press Cmd-U. The unit suite should be green.
2. Switch the scheme to `RydARUITests`. Run `tools/ci/sim_host_agent.py` first in a terminal (`SIM_UDID=booted python3 tools/ci/sim_host_agent.py`), then Cmd-U. Optional: CI already ran the same tests.

## Needs the Mac (signing, Xcode, App Store Connect)

| What | Why CI cannot do it | Fast way |
|---|---|---|
| Signed archive and install on a real iPhone | CI builds with `CODE_SIGNING_ALLOWED=NO`; no certificates or profiles live in the repo | Xcode → select your iPhone → Product → Run. The team (XLR6H6DKHH) and automatic signing are already in the project. |
| App Store Connect upload | Needs your Apple ID and distribution certificate | Product → Archive → Distribute App → App Store Connect → Upload (or `xcodebuild -exportArchive` with an export options plist). |
| App thinning size and the App Store "download size" per device | Thinning needs a signed export | After upload: App Store Connect → TestFlight → the build → file sizes. Compare with the unsigned proxy in `docs/results/ws18-mac-ci.md` (zipped Payload). Include the production `us.rydu` (about 130 MB, not in git) if offline-US ships. |
| TestFlight install on a clean phone | Needs the build uploaded and your device | TestFlight app → install → open once, check the first-launch prompts. |
| Live Activity on the Lock Screen and Dynamic Island | The simulator shows Live Activities poorly and has no Dynamic Island on every model | Start a trip on a Dynamic Island iPhone, lock the phone, look at the card. |

## Needs a real phone (hardware, sensors, other apps)

| What | Why a simulator cannot | Fast way |
|---|---|---|
| A real drive: GPS accuracy, speed noise, tunnels, GPS loss | CI plays perfect GPX fixes; real GPS has noise, drift and gaps | Start a trip, drive Old Wire Rd / Haden Rd in Benton County (`fixtures/README.md`), then open the debrief. Keep a passenger watching the screen. |
| Camera on a real road (the dash model) | The simulator has no camera. CI proves the model's numbers match Core ML on the Mac, not that it sees gravel | Mount the phone, turn Camera check on, drive one unpaved and one paved road, check the surface badge in Debug logs. |
| Real haptics (the two taps and the third vibration) | The simulator has no Taptic Engine | Start a trip on a real iPhone (a drive, or Xcode → Debug → Simulate Location with the iPhone attached) and feel for the taps when a warning speaks. Playing a GPX on the simulator cannot show this. |
| Siri, a phone call, FaceTime, alarms interrupting a spoken warning | `simctl` cannot place a call; CI posts the same AVAudioSession notifications and checks the fallback banner and the trip | Start a trip, trigger a warning, ask Siri a question as it speaks, then call the phone from another one. Expect the banner "Audio interrupted." with the words. |
| Bluetooth and car audio routes | No real route changes on a simulator | Connect to the car, start a trip, check the warning comes out of the car speakers and Maps keeps playing. |
| Background and locked phone for an hour | CI checks Home and return for seconds, not iOS suspension policies over time | Start a trip, lock the phone, drive 30 minutes, check the trip is still on and the Lock Screen card updates. |
| Thermal state and battery drain | The simulator has no battery or thermal model | Xcode → Debug → Gauges and Energy log during a 30 minute trip with the camera on. Settings → Battery for the percentage. |
| Real device performance numbers (launch time, memory, CPU) | CI numbers come from a simulator on a shared M-series VM. They compare builds with each other and do not predict an iPhone | Xcode → Product → Profile → App Launch, Allocations, Time Profiler on the lowest-end supported iPhone you own. |
| Low Power Mode behaviour | The simulator cannot enter it | Settings → Battery → Low Power Mode, start a trip, check the power notice on the drive screen. |
| Precise Location denied, Approximate only | The simulator grants precise location only through `simctl privacy` | Settings → Privacy → Location Services → RydAR → turn off Precise Location, reopen, check the "Turn on Precise Location" prompt. |
| Voice quality (Premium/Enhanced voices) | The simulator ships one default voice | Settings → Accessibility → Spoken Content → Voices, download Enhanced, listen to a warning. |

## Not applicable

CarPlay and Android Auto were removed from the product, so no CarPlay checks are listed.
