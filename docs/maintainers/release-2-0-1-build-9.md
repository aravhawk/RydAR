# RydAR 2.0.1 (build 9): App Review 5.1.1(iv) fix

Build 8 was rejected on December 9, 2026 (iPad Air 11-inch (M3)) under guideline 5.1.1(iv): a custom message appeared before the location request and our button said “Allow location”. Build 9 replaces it. It also carries the every-state-equal app from RydAR#68 (map no longer opens on Arkansas, About credits every road source equally). App Store version stays **2.0.1**; only the build number changes (9). Nothing here is signed, archived, uploaded or submitted.

Reply for Resolution Center: [app-review-reply-2-0-1-b9.md](app-review-reply-2-0-1-b9.md).

## Rule

Every RydAR button that leads into a system permission request says a neutral **Continue** (Continuar). No “Allow”, “Enable”, “Turn on” or “Grant” on our own buttons, in English or Spanish, in the label or the VoiceOver hint. The system alert follows directly; there is no skip on these steps (the system alert is where a person can refuse). A refused or restricted location shows a calm note and an **Open Settings** button (`UIApplication.openSettingsURLString`) where the app needs it. The note shows once in place, never repeats, and never re-requests.

Code: `ios/RydAR/PermissionStepCopy.swift`. Tests: `ios/RydARTests/PermissionStepTests.swift`, `ios/RydARUITests/FirstLaunchUITests.swift`, `HelpMapCurvesUITests.swift`.

## Audit of pre-permission steps

| Screen | Button before | Button after (EN / ES) | Leads to |
| --- | --- | --- | --- |
| Onboarding, Location row | Allow location / Permitir ubicación | Continue / Continuar | iOS location alert |
| Onboarding, location refused | Turn on location in Settings / Activa la ubicación en Ajustes | note + Open Settings / Abrir Ajustes | Settings app |
| Home, location not asked yet | Allow location / Permitir ubicación | Continue / Continuar | iOS location alert |
| Home, location off | Turn on location in Settings / Activa la ubicación en Ajustes | note + Open Settings / Abrir Ajustes | Settings app |
| Home, Precise Location off | Turn on Precise Location / Activa la Ubicación precisa | Open Settings / Abrir Ajustes | Settings app |
| Map, location not asked yet | Allow location / Permitir ubicación | Continue / Continuar | iOS location alert |
| Map, location off | (text only) | text + Open Settings / Abrir Ajustes | Settings app |

No other screen has a custom step in front of a system request. Camera (the first trip with Camera check on), Motion (the mount check and trips), the Sign log location request and temporary Precise Location are asked by iOS at the moment of use, with no RydAR button or message in front. There is no notification, microphone, speech-recognition or Live Activity permission request; Live Activities check `areActivitiesEnabled` only. The Settings screen has no permission button (Camera check is a switch that asks nothing).

**Help map curves** (Share / Not now) is about our optional anonymous data sharing, not a system permission, so its buttons stay. It never requests a permission and is not a gate: Not now continues into the app with sharing off, Share only records the choice, and neither is chained to a system alert (`PermissionStepTests`, `HelpMapCurvesUITests`).

## Spanish

New Spanish strings are machine-drafted and marked “pending native review” in the string catalog comments: Abrir Ajustes, the iPhone location request hint, the two location-off notes, the Location row text. “Continuar” was already in the catalog.

## Version

All ten `MARKETING_VERSION` entries are **2.0.1** and all ten `CURRENT_PROJECT_VERSION` entries are **9**, including the Live Activity extension. The installed-upgrade pins in `tools/ci/run_installed_upgrade.sh` and `tools/ci/upgrade/snapshot.py` expect 2.0.1 / 9 after upgrading from 2.0.0 / 7 and 1.0.0 / 5.

## What’s New (unchanged)

Updated data sharing preference screen: a clearer setup step lets you choose whether to help map curves with anonymous data. Plus fixes and polish.
