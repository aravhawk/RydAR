# Road data updates: plan

Gap G2 in issue #17. RydAR's road data is a **snapshot**. This plan says how fresh it is, how the app tells the rider, how it gets refreshed, and what the app does not know.

## What exists today

| Data | Source | Where it lives | Date the app can show |
|---|---|---|---|
| Arkansas curves | Arkansas GIS Office road centerlines (ROADS_ACF, MapServer layer 18), built by `tools/build_arkansas.py` | inside the app (`curves.sqlite`, `curves.rydc`) | **The date the data went into the app** (`ios/RydAR/RoadDataInfo.json`, `bundledOn`). The source's own extract date was not recorded by the build, so `extractDate` is `null` and the app says "The source's own date was not recorded." It does not guess. |
| Other states | OpenStreetMap through Geofabrik, built by `tools/osm` | state packs, downloaded on demand (not hosted yet; see docs/NATIONWIDE.md) | The pack manifest's `source_extract_date` per state, decoded as `sourceExtractDate` and shown in Settings, About. |
| Web map and stats | the same builds | `web/public/data`, `web/content/stats.json` | the build date in the data files |

## What the app tells the rider

- **Settings, About**: one line for Arkansas and one per installed pack with the data date, plus a footer: "RydAR's roads are a saved snapshot. It does not know about construction, closures, detours, or new or re-aligned roads, so a curve can differ from what RydAR says. Drive for what you see." (`RoadDataFreshness`.)
- **Road reports** (Settings): "Report a wrong or missing curve" stores a curve id (optional), a kind of problem, a short note, and the day, on the phone. The rider can email the list to `CurveReportMail.recipient` or share it. Nothing is uploaded by the app.
- **Site**: the iPhone app and How it works pages say the data is a snapshot and name construction, closures, detours, and new roads (`web/content/pages.mjs`).

## Refresh plan

1. **Record the extract date in every build.** `tools/build_arkansas.py` should write `RoadDataInfo.json` itself (source name, today's date as `bundledOn`, and the date the ArcGIS service was queried as `extractDate`) so the file is never hand-edited. Until then the file is edited by hand and `extractDate` stays null.
2. **Arkansas: rebuild with each app release**, at least twice a year, and whenever the state publishes a new centerline layer. Diff the curve count against the last build (`tools/stats/generate_stats.py --check`) and read the largest per-county changes before shipping.
3. **Other states: a pack host and a manifest** (docs/NATIONWIDE.md). Rebuild a state's pack from a new Geofabrik extract about quarterly. The manifest carries `source_extract_date`, so the app shows it without an app release. Packs are verified by size and sha256 before install.
4. **Reports feed the next build.** Someone reads emailed reports (they arrive in the mailbox set in `CurveReportMail.recipient`), checks each curve id against the data, and adds confirmed cases to the replay fixtures (docs gap G3: opposite carriageways, overpasses) and to a list of known-bad curves for the next rebuild. Reports are not counted as truth; one report changes nothing.
5. **Construction and closures stay out of scope.** There is no live feed and none is planned for launch. The app says so instead of implying it. A future option is a state DOT closure feed, which needs network at drive time and its own privacy review.

## What is not verified

- No field check of any of this on a device. The date lines are unit-tested; how they look in Settings was not seen on a phone.
- The mailbox in `CurveReportMail.recipient` has to exist and be read by a person before launch. If it does not, change the constant; the Share button works without it.
- The bundled Arkansas date is the date the data was bundled (Nov 28, 2026), not when the state last updated its roads.
