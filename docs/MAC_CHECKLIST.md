# Mac checklist: what only Arav's hands can do

WS19 ran everything else on a real Mac (Xcode 27.2, iOS 27.2 simulators, Apple silicon): unit tests, UI drives, Core ML on the Neural Engine, unsigned Release archive, MPS training, the labeling tool in two browser engines. Numbers and commands: `docs/results/ws19-mac.md`. What is left needs a real phone, your Apple account or your car. Each line says how.

[WS18 hosted CI results](results/ws18-mac-ci.md) list the simulator/runtime matrix, unsigned size, and UI scenarios still unverified. To run just the unit suite on a Mac, open `ios/RydAR.xcodeproj`, select scheme `RydAR` and an iPhone simulator, and press Cmd-U.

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

- **First-launch units:** Select km/h, finish onboarding, relaunch without resetting data, and check Settings → Use metric. In the hosted UI test the persisted preference stayed imperial after the automated tap. Verify whether a direct tap on the segmented Picker writes the preference.
- **Location at Largest Accessibility Text:** In both English and Spanish, scroll onboarding to the location row, grant location, then confirm Start trip is enabled on Home. Four hosted tours still reached Home without a grant.
- **Haden warning sequence (safety follow-up):** With a passenger observing, verify the time and content of the curve warning, especially at the beginning of the group. One complete simulator trace spoke grouped 10 mph, then 13 and 12 mph, without a standalone 17 mph warning. Simulator grouping and timing do not establish what happens on the road.

## Your Apple account and certificates

- **Signing and device install:** team XLR6H6DKHH and automatic signing are in the project. Xcode → select your iPhone → Run. No certificate or profile is in the repo.
- **App Store Connect upload:** Product → Archive → Distribute App → App Store Connect. WS19 only built an unsigned archive.
- **App thinning and real download size:** after the upload, App Store Connect → TestFlight → the build → size per device. The unsigned proxy is in `docs/results/ws19-mac.md`; add `us.rydu` (about 130 MB, not in git) to the bundle first if the offline-US flag ships, because it is not in the measured archive.
- **TestFlight on a clean phone:** install from TestFlight, open once, check onboarding and every first-launch prompt.
