# Proposed docs fixes after gate reconciliation (not applied, no deploy)

## CC BY-SA 4.0: Colorado provenance facts

- Source: "CDOT Local Roads + Major Roads + Highways (CDOT open data, statewide)", Colorado Department of Transportation, Division of Transportation Development. Item `f031695aeaeb42a0b86e4887108d03c8`. Endpoint `dtdapps.codot.gov/.../open_data_sde/FeatureServer/14`, checked 2026-11-29.
- Recorded license text: "This work is licensed under a Creative Commons Attribution-ShareAlike 4.0 Generic License." The item adds "There are no restrictions and legal prerequisites for using the data set." CC has no "4.0 Generic"; 4.0 is "International". The publisher's exact intent is unverified.
- Use in the shipped data (`national-provenance.md`, CO row): 197,350 official records out of 626,296 total, 277,378 warnable. Distributed inside `us.rydu`, release `data-us-exact-v1`, SHA-256 `d928ca8e…af617`.
- Attribution: listed in Settings → About → Credits (`AgencyCredit` "co", candidate `27f1390`) with the license name and a modification note.
- Open for owners, not answered here: whether ShareAlike reaches the derived curve database distributed with the app, how it interacts with ODbL for the same records, and whether the website tiles or hosted dataset also carry CO-derived records. That last point was not checked.

## Website privacy copy (`web/content/pages.ts`, line 195 at a152319)

Current: "What Reset all data removes: your trips and passes, what RydAR learned about your braking, passes waiting to be shared, the signing key, your road reports, the teen lock, and your tire, sharing, and camera choices."
Proposed: insert "your saved routes," after "your road reports," to match the app's `PrivacyCopy.resetRemoves` at `27f1390`.

This is a `web/` change, so production Netlify builds on merge to main. Apply it only after the gate, in a commit Alfred schedules. Run `pnpm test` (`privacy-copy.test.ts`) before merging.
