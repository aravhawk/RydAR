# WS14: accessibility, language, units (issue #17: A1-A5, B1, B2, D4)

Branch: `conrad/ws14-access-language`, based on `conrad/integration`.
Nothing here was run on a device. Every claim marked "verified" means a unit test or the macOS CI run covers it. Anything about how it feels or sounds in a car is **unverified**.

## Safety rules this work follows

- The trip engine decides **if** and **when** a warning fires. Nothing in WS14 touches that decision (`TripEngine.ingest`, look-ahead, advisory speed, personalization). The new code sits behind the engine's two calls, `playCurveTap()` and `speakWarning(_:)`.
- A setting can only change the delivery channel. `WarningDeliveryPlan.channels` is the only place a style becomes channels, and it always keeps at least one of voice, vibration, or a banner the driver can see. Where it cannot (the style asks for a channel that is not available), it falls back to vibration, then to voice.
- Units, language, high contrast, landscape and "Why this speed?" never change the advisory speed. The explanation sheet is computed from the same `screeningRange` and `screeningFriction` the warning used, and a test compares them.
- Nothing new is uploaded. No new permission. No new network call. All new data (warning style, units override, high contrast) stays in `UserDefaults` on the phone.

## A1. Warning style, banner, visual-only alert (done)

| | |
|---|---|
| Setting | Settings > Warnings > Warning style: Voice and vibration (default), Vibration only, Screen only, Voice, vibration, and screen |
| Code | `WarningStyle.swift` (new), hook: `TripEngine.bundled()` wraps `SpeechPrompt` in `StyledPrompt`; `TripScreenBridge.alert`; banner in `DriveScreen` / `DriveAccessibility.swift` |
| Banner | Full-width red banner (white on red, 8.2:1) with a symbol and the same sentence the voice speaks. It shows on every adult trip while RydAR is on screen, for 8 seconds, with a short pulse unless Reduce Motion is on. |
| Visual only | The banner is the channel while the screen can be seen. On a teen trip (no screen), with the screen locked, or with another app in front, it **vibrates instead**. |
| Vibration only | Two vibrations plus the banner, no voice. If a device cannot vibrate (not an iPhone), voice stays on. |
| Default | Unchanged: two vibrations then speech, plus the new banner on the adult screen. |

Tests (`WarningStyleTests`, `DriveScreenWiringTests`):
- all 4 styles x all 4 environments reach the driver;
- a seeded property test of 5,000 random style and environment draws: always at least one perceivable channel, the banner only counts when the screen is visible, no vibration is claimed on a device that cannot vibrate;
- a second seeded property test: `all` never loses a channel the standard style has;
- `StyledPrompt` with a spy: every engine tap+speak pair reaches the spy or the banner under every style, the spoken line is passed through unchanged, trip lifecycle calls pass through;
- the banner alert reaches `TripScreenBridge`, and a teen trip marks there is no screen.

Limits: haptic strength with System Haptics off, how vibration feels in a helmet or through a handlebar mount, and the banner's legibility in sunlight are **unverified**. The banner is not shown for warnings that fire while RydAR is in the background (nothing to see there), and vibration covers that case.

## A2. VoiceOver for the drive screen (done, announcement logic tested; device behavior unverified)

- The curve readout (distance, road, advice, surface, range) is one VoiceOver element that reads in order: "Next curve in 400 ft. Main Street. Suggested speed: 25 mph. Paved. Suggested range 22 to 25 mph." It carries the `updatesFrequently` trait.
- The header (trip title and sound state) is one element. The camera card is one element. Pause and Resume have a hint ("Stops warnings until you resume."). The banner has the highest sort priority.
- **Double-speaking decision:** when the warning is spoken (voice channel on), VoiceOver is **not** sent an announcement, because the spoken warning is already the audio and a second voice would talk over it. When the voice is off (Vibration only, Screen only), the banner line is posted as an `AccessibilityNotification.Announcement` so VoiceOver or a braille display carries it. `voiceOverAnnouncement(for:voiceOverRunning:)` is the pure function, tested for both cases.
- Map pins now carry an `accessibilityValue` with surface, radius and suggested speed, and the filter chips have a hint describing the line style.
- Considered and rejected: a Magic Tap shortcut for Pause, because an accidental two-finger double tap would silence warnings.

Not covered: no XCUITest. Adding a UI test target means a new target and scheme in `project.pbxproj`, which I could not compile or run on this machine; a bad edit would break the whole project. The VoiceOver summary, the announcement rule and the rendering at the largest text size are unit-tested instead (see `DriveAccessibilityTests`, `DriveScreenWiringTests`). VoiceOver focus order and actual speech collisions are **unverified** on a device.

## A3. Landscape (done for the drive screen, camera rotation unverified on a device)

- `Info.plist` now allows landscape left and right on iPhone.
- `DriveScreen` switches layout on the vertical size class: in landscape the readout scrolls on the left, the camera card and Pause sit on the right. Other screens already scroll.
- The camera road crop used a fixed portrait rotation. `DashOrientationTracker` follows device orientation while the camera runs (`DashOrientation.imageOrientation(for:)` is tested for all four poses, face up/down keep the last pose) and `roadBuffer` uses it, so the lower-center crop stays on the road under the car in a landscape mount. Portrait behavior is unchanged (the default pose is `.right`).
- Upside-down portrait is not a supported UI orientation; the camera still handles the pose.

Limits: the real camera frame orientation per pose is derived from Apple's documented sensor orientation and is **unverified on a device**. The crop is tested; the rotation on real frames is not.

## A4. Low vision (done)

- Increase Contrast (system) and a new Settings switch "High-contrast drive screen" turn on high-contrast mode: secondary text becomes primary, the warning color becomes a 9.3:1 (light) or 14:1 (dark) color, and the banner is 8.2:1. Bold Text also upgrades secondary text. Ratios are asserted in tests (7:1).
- Dynamic Type cap review: the old cap was `accessibility1` because the screen did not scroll. The readout now scrolls with Pause pinned, so the cap is **raised to accessibility3**. At accessibility2 and above the camera card moves into the scrolling area so Pause keeps its room. The layout is smoke-tested at accessibility3 in portrait and landscape.

## A5. Color-blind-safe map (done)

- Paved: solid line, round markers, width 5. Unpaved: dashed line (7 on, 5 off), diamond markers, width 6. Selected curves are heavier in both.
- The Paved and Unpaved filter chips show a sample of their line and have an accessibility hint. The curve sheet states how the surface is drawn. Hue is kept, so nothing is lost for people who see color.
- Tests: `MapEncodingTests` (differs in dash, width and marker, not only color).

Limit: not rendered through a color-blind simulator.

## B1. Localization (done: English + Spanish; French (Canada) skipped)

- `ios/RydAR/Localizable.xcstrings`: about 230 entries, English source plus Spanish, with plural variations for "N curves over the suggested speed", "N roads", and "N curves".
- `InfoPlist.xcstrings`: Spanish camera, location, precise-location and motion purpose strings. The English text in the catalog must match `Info.plist` (a test checks it). If another workstream rewrites a purpose string, update the matching English and Spanish entry.
- `SpokenCopy.swift`: the warning and every sentence with numbers (speed, grouped curves, distances, "half mile", decimals) is built in code per language, not by catalog lookups, so the grammar ("1 milla por hora" vs "25 millas por hora", "media milla", "un cuarto de milla", "1,5 kilómetros" in es_ES vs "1.5" in es_MX) is deterministic and testable without switching the simulator language. Spoken Spanish says "millas por hora" and "kilómetros por hora"; on screen the short "mph" and "km/h" stay.
- **Voice locale:** `SpeechVoicePicker.warningLanguage` now keeps an English or Spanish device's own regional voice (es-MX, es-US, es-ES, en-GB...) and still uses en-US for any other language. This changes one old assertion (`es-MX` used to map to en-US), updated in `TripEngineTests`.
- View strings stay English in the models and are looked up at display time (`localizedText` / `LocalizedStringKey`), so model tests and logs are unchanged. The Lock Screen card text is localized when it is sent to ActivityKit.
- Check: `tools/i18n/check_catalog.py` (CI Python job, `tools/tests/test_i18n_catalog.py`) fails on a SwiftUI or `String(localized:)` literal missing from the catalog, a missing Spanish value, or a dropped placeholder. `LocalizationTests` repeats the key and placeholder checks in Swift and adds sentence tests for both languages.
- Length test: Spanish may be at most 2x the English length plus 8 characters (it is: the worst case is 2.0x on short labels). This is a length-budget test, not a pseudo-locale render.

Not covered: the Study screens (research only, English participants), the Live Activity widget's own static word "RydAR", the website (`web/` is owned elsewhere; no Spanish pages were added, and `hreflang` is not set). The Spanish was written by an AI, not a native reviewer, so have a Spanish speaker read it before launch. **Unverified** visually on a Spanish simulator: truncation in tight buttons.

## B2. Units from region (done)

- First run: `UnitDefaults.migrate` runs at launch. A **new** install takes its region: US and a few others imperial; **Great Britain mph with metric distances** (as the issue asked; real UK road signs use miles and yards for distance, so this is a deliberate product call and is one line in `UnitDefaults.profile`); everywhere else metric.
- **Existing installs do not change:** an install that finished onboarding and never saved a unit choice was showing imperial, so it is saved as imperial. A saved choice is never overwritten. The migration is idempotent. All three are tested.
- Speed and distance can now differ: Settings > Units has "Use metric" (sets both) and a "Distances" picker (same as speed, meters and kilometers, feet and miles). Onboarding shows a speed units picker with the region default and a sentence naming the units.
- "Reset all settings" returns to the region default, not always imperial.

## D4. Why this speed? (done)

- `WhyThisSpeedSheet` states in plain language: the radius, the recorded surface (or that the camera lowered it), that RydAR assumes a wet road and the grip number it used, that worn tires lower it, that the range allows 2 percent of banking either way and the spoken number is the low end rounded down, and that it is a guide and **not a posted limit**. Localized.
- It is offered while parked only: on the debrief for every over-speed curve, in the map curve sheet, and on the paused drive screen. It is deliberately not on the live drive screen, so nobody opens a sheet while moving.
- Tests: `WhyThisSpeedTests` (numbers match the warning's range and advisory; tread, gravel, camera-lowered, metric).

## Files

New: `WarningStyle.swift`, `SpokenCopy.swift`, `UnitDefaults.swift`, `DriveAccessibility.swift`, `WhyThisSpeed.swift`, `MapEncoding.swift`, `DashOrientation.swift`, `Localizable.xcstrings`, `InfoPlist.xcstrings`, `tools/i18n/check_catalog.py`, and tests.
Edited hooks: `TripEngine.bundled()` (one line), `TripScreenBridge` (alert and relay), `DriveScreen` (rewritten), `Screening.swift` (units and sentence builders delegate to `SpokenCopy`), `SettingsScreen`, `OnboardingScreen`, `MapScreen`, `DebriefScreen`, `Info.plist`, `project.pbxproj` (Spanish region only).

## Verification summary

- macOS CI (`conrad-temp-macos.yml`): builds the app and runs all iOS tests on the simulator; Python job runs the catalog check.
- Not run on a device: voice, vibration, VoiceOver, landscape camera, sunlight legibility, Spanish rendering.

## Spanish copy fix: suggested range connector (needs native review)

The drive and map screens built the suggested speed range with an English "to" even in Spanish ("Rango sugerido 18 to 23 km/h"). The range now comes from one formatter, `suggestedSpeedRangeText`, backed by the catalog key `%lld to %lld %@` with the Spanish value `%1$lld a %2$lld %3$@`. The VoiceOver summary also strips trailing punctuation from each part before joining with ". ", which removes the doubled period. **Needs native-Spanish review:** "Rango sugerido 18 a 23 km/h" and the new catalog entry. Spoken warnings are built in `SpokenCopy` and are unchanged, in English and in Spanish.
