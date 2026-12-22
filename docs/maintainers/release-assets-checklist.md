# v3 release notes and screenshot asset checklist

Status as of candidate `1b83d0c` (draft PR #85). The release owner fills in the exact release SHA. Do not tick an item from a simulator if it says "physical". Do not upload or publish any asset whose label is missing.

Every image and video must carry one of these labels in its file name or caption, and in the PR that adds it:

- **SIMULATED REPLAY**: iOS Simulator with a GPX or `legs.json` location feed. Not a drive. Speech is not audible; captions come from the app's cue log.
- **PHYSICAL, PARKED**: a real iPhone, not moving.
- **PHYSICAL, DRIVE**: a real iPhone on a real road, recorded by a passenger or a fixed mount, never by the driver.

No accuracy, battery, safety or adoption number may appear on an image.

## Release notes

| Item | Source | Status |
|---|---|---|
| What's New in 3.0 | `web/content/app-store.ts`, generated into [app-store-copy.md](../app-store-copy.md) by `pnpm run build` | Drafted. Says Curve Brief, Trip Recap, "Spoken curve warnings are unchanged." It does not mention Drive Ready's low-volume note; the product lane decides whether to add it. |
| Version and build | `MARKETING_VERSION = 3.0`, `CURRENT_PROJECT_VERSION = 10` | Set in the candidate |
| Spanish What's New and v3 strings | `Localizable.xcstrings` | Checked against existing wording; **native-speaker review pending** ([v3 Spanish review](v3-spanish-review.md)) |
| App Review notes for 3.0 | [app-store-copy.md](../app-store-copy.md#app-review-notes) | Present from 2.0.1; add a line on GPX import (local only, Reset all data deletes routes) |
| GitHub release text | none yet | Write after the App Store release, quoting only the [release status](../RELEASE_STATUS.md) facts |
| "Released" wording anywhere in the repo or site | README, `docs/RELEASE_STATUS.md`, `web/content` | Only after 3.0 is live |

## Screenshots

Slots and sizes: [App Store screenshots](app-store-screenshots/README.md) (iPhone only, 1206 × 2622 medium and 1320 × 2868 large Dynamic Island, English and Spanish).

| Screen | Label allowed | Status |
|---|---|---|
| Home with **Curve Brief** button and **Brief ready** card | SIMULATED REPLAY or PHYSICAL, PARKED | Pending. Not captured. |
| Home with the low-volume note | PHYSICAL, PARKED only (the simulator's volume is not a phone's) | Pending |
| Curve Brief on the demo route (two equally sharp bends, different forecasts) | SIMULATED REPLAY | Pending |
| Drive screen during a cue | SIMULATED REPLAY; PHYSICAL, DRIVE only with a passenger operator | Pending |
| Trip Recap after the demo drive | SIMULATED REPLAY | Pending |
| Teen driver mode | SIMULATED REPLAY or PHYSICAL, PARKED | Pending |
| Existing 2.0 Home and Settings captures | SIMULATED REPLAY | Out of date: taken at `617d7cf` with Arkansas-only copy. Regenerate. |

## Demo video

The [demo recording guide](v3-demo-recording.md) and `fixtures/brief-demo/record-sim.sh` belong to the product lane. Rig B (simulator) gives a SIMULATED REPLAY with captions, not audio. Rig A (iPhone) has not been run. Neither has been recorded on a Mac yet.

## Before upload

- [ ] Every asset carries its label, and the label matches how it was made.
- [ ] No asset shows a phone being handled by the driver while moving.
- [ ] Curve counts in any caption are 10,492,379 "curves in the dataset", never "unique" or "every curve".
- [ ] No copy says safe road, crash prevention, first, or only.
- [ ] English and Spanish sets match.
- [ ] Captured at the release SHA, which is recorded next to the assets.
