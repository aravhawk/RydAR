# Road data updates: plan

Gap G2 in issue #17. RydAR's road data is a **snapshot**. This plan says how fresh it is, how the app tells the rider, how it gets refreshed, and what the app does not know.

## What exists today

| Data | Source | Where it lives | Date the app can show |
|---|---|---|---|
| Arkansas curves | Arkansas GIS Office road centerlines (ROADS_ACF, MapServer layer 18), built by `tools/build_arkansas.py` | inside the app (`curves.sqlite`, `curves.rydc`) | The date the data went into the app is recorded (`ios/RydAR/RoadDataInfo.json`, `bundledOn` 2026-11-28; `extractDate` is `null` because the build did not record the source's date). `RoadDataFreshness.bundled()` can read it, but no screen in the current build shows it (checked at `1b83d0c`). |
| 49 states and DC | OpenStreetMap through Geofabrik, TIGER/Line, HPMS and ten agency layers, conflated by `tools/sources` and packed by `tools/rydu` | inside the app since 2.0 (`us.rydu`, release [`data-us-exact-v1`](https://github.com/aravhawk/RydAR/releases/tag/data-us-exact-v1), published 2026-12-06) | **None.** Settings, About shows the road data sources but no date for the national file. State packs (the older on-demand plan, docs/NATIONWIDE.md) are off in the shipping configuration. |
| Web map and stats | the same builds | `web/public/data`, `web/content/stats.json` | the build date in the data files |

## What the app tells the rider

- **Settings, About**: the road data sources (`CoverageCopy.roadDataSource`), one line per installed state pack with its data date (no packs are installed in the shipping configuration), plus a footer: "RydAR's roads are a saved snapshot. It does not know about construction, closures, detours, or new or re-aligned roads, so a curve can differ from what RydAR says. Drive for what you see." (`RoadDataFreshness`.)
- **Road reports** (Settings): "Report a wrong or missing curve" stores a curve id (optional), a kind of problem, a short note, and the day, on the phone. The rider can open a draft to `support@rydar.org` (`CurveReportMail.recipient`) or share it. Nothing is sent by the app. If the rider sends an email, the message and sender address are visible to support; review the draft and avoid unnecessary personal details.
- **Site**: the iPhone app and How it works pages say the data is a snapshot and name construction, closures, detours, and new roads (`web/content/pages.ts`).

## Refresh plan

1. **Record the extract date in every build.** `tools/build_arkansas.py` should write `RoadDataInfo.json` itself (source name, today's date as `bundledOn`, and the date the ArcGIS service was queried as `extractDate`) so the file is never hand-edited. Until then the file is edited by hand and `extractDate` stays null.
2. **Arkansas: rebuild with each app release**, at least twice a year, and whenever the state publishes a new centerline layer. Diff the curve count against the last build (`tools/stats/generate_stats.py --check`) and read the largest per-county changes before shipping.
3. **Other states: a new `us.rydu` with an app release.** Since 2.0 the national file ships inside the app, so new road data reaches drivers only through an App Store update. Rebuild with the exact-radius recipe (`tools/rydu/README.md`), publish it as a new data release, update the pin in `tools/ci/fetch_us_rydu.sh`, and pass the identical-warnings gate before release (the gate compares engine versions on the same data; a data refresh changes warnings by design, so review the differences instead). The older state-pack plan (docs/NATIONWIDE.md: a pack host and a manifest with `source_extract_date`) is not configured.
4. **Reports feed the next build.** Someone reads emailed reports (they arrive in the mailbox set in `CurveReportMail.recipient`), checks each curve id against the data, and adds confirmed cases to the replay fixtures (docs gap G3: opposite carriageways, overpasses) and to a list of known-bad curves for the next rebuild. Reports are not counted as truth; one report changes nothing.
5. **Construction and closures stay out of scope.** There is no live feed and none is planned for launch. The app says so instead of implying it. A future option is a state DOT closure feed, which needs network at drive time and its own privacy review.

## What is not verified

- The app shows no data date at all in the shipping configuration: not for Arkansas, not for the national file. A driver cannot see how old the road data is.

- No field check of any of this on a device. The date lines are unit-tested; how they look in Settings was not seen on a phone.
- The mailbox in `CurveReportMail.recipient` has to exist and be read by a person before launch. If it does not, change the constant; the Share button works without it.
- The bundled Arkansas date is the date the data was bundled (Nov 28, 2026), not when the state last updated its roads.
