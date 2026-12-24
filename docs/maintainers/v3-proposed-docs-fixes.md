# Docs and website fixes after gate reconciliation (on `rydar/v3-docs-after-gate`; not merged, not deployed)

## CC BY-SA 4.0: Colorado provenance facts

- Source: "CDOT Local Roads + Major Roads + Highways (CDOT open data, statewide)", Colorado Department of Transportation, Division of Transportation Development. Item `f031695aeaeb42a0b86e4887108d03c8`. Endpoint `dtdapps.codot.gov/.../open_data_sde/FeatureServer/14`, checked 2026-11-29.
- Recorded license text: "This work is licensed under a Creative Commons Attribution-ShareAlike 4.0 Generic License." The item adds "There are no restrictions and legal prerequisites for using the data set." CC has no "4.0 Generic"; 4.0 is "International". The publisher's exact intent is unverified.
- Use in the shipped data (`national-provenance.md`, CO row): 197,350 official records out of 626,296 total, 277,378 warnable. Distributed inside `us.rydu`, release `data-us-exact-v1`, SHA-256 `d928ca8e…af617`.
- Attribution: listed in Settings → About → Credits (`AgencyCredit` "co", candidate `27f1390`) with the license name and a modification note.
- **Hosted Hugging Face dataset** (`aravhawk/rydar-curves`). Its manifest summary is `web/content/curve-totals.json`: built from `us.rydu` `data-us-exact-v1` (SHA-256 `d928ca8e…af617`), `excluded_states: []`, Colorado `curves: 277378, hosted: true`. Published by `Publish curves to Hugging Face` run 48483798306 (main `8439cc0`, 2026-12-10), where "Publish to Hugging Face" succeeded with `EXCLUDE_STATES` empty. Runs 48482068973 and 48473896681 skipped the publish step. `us.rydu` holds only warnable curves, and 277,378 is Colorado's warnable count in `national-provenance.md`, so every Colorado record in the shipped file is in the hosted tiles.
- **Site chunk** `web/public/data/curves/CO.json.gz`: 3,200 records (the sharpest per county, decoded from the same `us.rydu` by `tools/site_curves/rydu_export`). It is on `main` (blob `ae6f3f50`), so the production site serves it.
- **Per-record source is not stored** in `us.rydu`, the hosted tiles or the site chunk. The inputs were 197,350 CDOT, 272,384 OpenStreetMap, 0 HPMS and 156,562 TIGER records out of 626,296 Colorado records before the warnable filter, but how many hosted or site records came from CDOT cannot be counted from the published files. No data was changed.
- Open for owners, not answered here: whether ShareAlike reaches the derived curve database distributed with the app, how it interacts with ODbL for the same records. The hosted tiles and the site chunk do carry Colorado records from the same file (above). Whether CC BY-SA 4.0 ShareAlike then applies to those public files is part of the same question.

## Website copy (applied on this branch; not deployed)

Three claims in `web/content/pages.ts` did not match the app source at `a152319`:

| Page | Before | After | App evidence |
|---|---|---|---|
| /iphone-app, "Where does it warn?" | "Warnings play where RydAR has curve data for the road; where it has none, the app says so instead of guessing." | "Warnings play only where RydAR has curve data for the road. Outside the area its curve data covers, the app says no warnings will play there. Inside that area, a road or curve missing from the data gets no warning and no notice, so drive for what you see." | `CoverageCopy.homeExplanation` and the `leftCoverage` notices fire only outside the coverage outline; inside it, a missing curve produces nothing |
| /how-it-works, "How current is the road data?" | "It is a snapshot, not live. The app shows the date of the data in Settings under About." | "It is a snapshot, not live, and the app does not show the date it was built from." | Settings → About shows the source line and installed-pack dates only; `RoadDataFreshness.bundled` is never displayed |
| /data-and-privacy, "What Reset all data removes" | "…your road reports, the teen lock, and your tire, sharing, and camera choices." | "…and camera choices. From version 3.0, it also deletes the GPX routes you imported for Curve Brief." | `TripScreenBridge.deleteAllData` calls `RouteLibrary.shared.deleteAll()` |

`web/test/site-claims.test.ts` checks the new wording and cross-checks the app source, so the copy fails tests if the app changes. It passes 3 of 3 on this branch and fails on the old copy. Netlify builds production on any `web/` change merged to main, so merge only after the gate, in a scheduled release commit.
