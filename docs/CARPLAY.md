# CarPlay and Bluetooth car audio

Status: **spoken alerts are routed through the same audio session on every output, and that is tested with a fake session. CarPlay itself (an on-screen CarPlay app) is not built.** It needs an Apple entitlement and signing changes that this project has not requested. Nothing in the shipping build was changed for it: no entitlement, no Info.plist scene entry, no new capability.

## What works today (gap C1 part a)

RydAR plays warnings through an `AVAudioSession` with category `.playback`, mode `.voicePrompt`, and the options `[.duckOthers, .interruptSpokenAudioAndMixWithOthers]` while an alert plays, then `[.mixWithOthers]` between alerts (`ios/RydAR/SpeechPrompt.swift`). iOS sends that session to whatever output the driver already uses. When the phone is connected to a car with CarPlay or Bluetooth audio, the alert comes out of the car speakers and Maps or music is ducked, as it is on the phone speaker.

Tests (`ios/RydARTests/AlertAudioTests.swift`), using a fake session:

- the category, mode and both option sets are exactly the ones above (ducking and interrupting spoken navigation prompts is unchanged);
- the same session settings are applied whether the output is the built-in speaker, CarPlay (`carAudio`), Bluetooth A2DP/HFP, headphones or AirPlay;
- interruptions (phone call, Siri) and route changes (headphones unplugged, car connected or disconnected) re-activate the session, and an alert cut off mid-sentence falls back to a third vibration plus an on-screen banner with the warning text;
- a failed activation retries three times, then falls back the same way instead of dropping the alert silently;
- a quiet phone on the speaker or headphones gets a "volume is low" banner at the start of a trip, and a car or Bluetooth route does not.

**Not verified in a car.** The simulator cannot connect to CarPlay audio, so nothing here has been heard through a real head unit. A drive with a CarPlay car and a Bluetooth-only car is still needed before the FAQ can say alerts play through the car.

## What a CarPlay app would need (gap C1 part b)

1. **Entitlement from Apple.** CarPlay apps need a CarPlay entitlement granted by Apple on request (developer.apple.com/contact/carplay). Apple grants it per app category. The categories as of this writing are audio, communication, driving task, EV charging, fueling, parking, navigation (turn-by-turn) and quick food ordering. A curve-warning companion does not clearly fit one of them. The closest candidates are:
   - `com.apple.developer.carplay-driving-task` ("driving task" apps, templates only, no map), or
   - `com.apple.developer.carplay-maps` (turn-by-turn navigation), which Apple restricts to apps that give directions and which RydAR does not.
   Which one Apple would accept, if any, is unknown until the request is answered. Apple's CarPlay App Programming Guide and the entitlement request form are the authority; this document is a plan, not an approval.
2. **Signing.** Adding the entitlement means adding it to `RydAR.entitlements` and to the provisioning profile in the Apple developer account. This is a signing change and has to be made by the account owner. It was deliberately not done here.
3. **Scene configuration.** CarPlay runs as a second scene. `Info.plist` needs a `UIApplicationSceneManifest` entry under `UISceneConfigurations` with role `CPTemplateApplicationSceneSessionRoleApplication`, a delegate class that conforms to `CPTemplateApplicationSceneDelegate`, and the app's main scene kept as a separate entry. Today `UISceneConfigurations` is empty and the app uses a SwiftUI `WindowGroup`.
4. **Templates.** A driving-task app shows `CPTemplate` screens only. A reasonable first version:
   - a `CPInformationTemplate` titled "Next curve" with the distance, the advisory speed and the road name, refreshed when the drive snapshot changes;
   - a `CPAlertTemplate` for a warning (`"Curve ahead. 25 mph."`) with one action, dismiss, shown while the spoken alert plays;
   - a `CPListTemplate` root with "Start trip" and "End trip" rows (the driver gate still applies: a teen or passenger choice is made on the phone).
   The existing `TripScreenBridge` already publishes everything these templates need (`drive.distanceMeters`, `advisoryNotice`, `isPaused`), so the templates are a view over that object and add no new data flow.
5. **Review.** CarPlay apps get a separate review. Expect questions about distraction: keep text short and avoid any interaction beyond start and end.

## Scaffold (not built)

`docs/carplay-scaffold/RydARCarPlaySceneDelegate.swift.txt` has the scene delegate and the three templates above. It is a text file outside every Xcode target (the `ios/` folders are synchronized groups, so nothing under `docs/` is compiled) and it needs the entitlement and plist change before it can be moved into the app. It was not compiled against the CarPlay SDK on this machine.

## Order of work if this goes ahead

1. Request the entitlement and say which category.
2. Test alerts in a CarPlay car and a Bluetooth-only car (the part this repo cannot do).
3. After approval: add the entitlement and scene manifest entry, move the scaffold into `ios/RydAR/`, build and test on a CarPlay simulator (Xcode's "I/O > External Displays > CarPlay").
