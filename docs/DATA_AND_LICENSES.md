# Data, counts and licenses

This page explains the curve counts, source terms and license boundaries. The v3 candidate uses the documented pinned nationwide file and legacy Arkansas store. A source listing or attribution is not legal clearance.

## Which curve count to quote

| Number | What it counts | Source | Use it? |
|---|---|---|---|
| **10,492,379** | Warnable curve records in the store the app ships: 10,339,070 from `us.rydu` (49 states and DC) plus 153,309 from the Arkansas legacy store | `web/content/curve-totals.json`, from the published dataset manifest (`4477da2e…79e6c`) | **Yes.** Call it "curves in the RydAR dataset" or "curve records". |
| 20,789,032 | All curve records stored in `us.rydu`, including ones the engine never warns on (`canWarn` false) | Sum of the `app.curves` column in [national-provenance.json](results/national-provenance.json) | Only when describing the file. |
| 6,810,279 | The older OpenStreetMap-only state packs, by county. The website's fallback map still draws from it. | `web/content/stats.json`, `data/county-counts.json` | **No.** It is stale for the app. See [curve hosting](maintainers/curves-hosting.md#what-the-page-counts). |

**10,492,379 is a count of records, not of distinct bends on the ground.** The national build conflates several sources, so the same bend can appear in more than one record. The national audit ([run 50994029433](https://github.com/aravhawk/RydAR/actions/runs/50994029433)) reconciled the total with 0 state or county mismatches and 0 duplicate IDs, and also flagged 59,207 near-duplicate geometry cases (pairs of records with nearly the same polyline), 2,482 records whose stored radius is more than twice their average radius, and 484 records the shipping store did not return to a nearby query. Nobody has deduplicated or field-checked the set. Do not write "10 million unique curves" or "every curve in America".

`pnpm run build` (`web/scripts/check-seo.ts`) fails if the site, `llms.txt` or `README.md` quotes a curve count that is not in `curve-totals.json`, or any other seven-digit number that matches no count in the two files. It refuses 6,810,279 outright in those files.

## Road data sources

The licensing gate and the per-state decisions are in [app licensing](results/app-licensing.md), and the per-state counts by source are in [national provenance](results/national-provenance.md). In short:

| Source | Terms | Used for |
|---|---|---|
| [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors, through Geofabrik extracts | ODbL 1.0: attribution and share-alike for the database | Every state except Arkansas |
| [US Census Bureau TIGER/Line](https://www.census.gov/geographies/mapping-files/time-series/geo/tiger-line-file.html) | US government work, public domain | Every state except Arkansas; county boundaries |
| [FHWA HPMS](https://www.fhwa.dot.gov/policyinformation/hpms.cfm) | US government work, public domain | Most states |
| State or district agency centerlines: AK DOT&PF, CDOT (CO), DDOT (DC), Iowa DOT, KYTC (KY), MassDOT, MDOT via MARIS (MS), NJOGIS (NJ), SDDOT (SD), UGRC (UT) | Varies: CC BY 4.0 (DC, IA, UT), CDOT originally fetched via CC BY-SA 4.0 (CO); same-source Colorado state marketplace publications marked Public Domain (see review below), CC0 (KY), public domain (MA, MS), stated redistribution permission (AK, SD), derived-content redistribution with source acknowledgement ([NJGIN terms](https://www.nj.gov/njgin/edata/roads/)). Wording per state: [states.json](data-sources/states.json) | Those ten jurisdictions |
| [Arkansas GIS Office](https://gis.arkansas.gov/) road centerlines (ROADS_ACF) | ACF program public-domain declaration; current portal links CC BY 4.0, item license field blank (see review below) | The legacy Arkansas store, unchanged since v1 |

State layers that were restrictive or had no reuse grant were left out, and the build used OSM, TIGER and HPMS for those states instead. Virginia's VDOT inputs were used for evaluation only. A source being listed here is a recorded decision, not legal clearance.

**Attribution (fixed in candidate commit 27f1390).** Settings → About → Credits (`RoadDataCredits` and `AgencyCredit` in `ios/RydAR/DashCreditsScreen.swift`) lists OpenStreetMap, TIGER/Line, HPMS and each of the 11 agencies, with its license or terms and a note that RydAR derived and modified the data. `V3CandidateCopyTests` fails if `national-provenance.md` gains an agency source the screen does not credit.

**Distribution provenance (2026-12-22).** Colorado: original ArcGIS [Local Roads](https://www.arcgis.com/sharing/rest/content/items/f031695aeaeb42a0b86e4887108d03c8?f=json), [Major Roads](https://www.arcgis.com/sharing/rest/content/items/4bb02ea6e92246e49e7dfcb70d86bbf1?f=json), and [Highways](https://www.arcgis.com/sharing/rest/content/items/c4950c389d0e4c759c821993d9c38e98?f=json) remain CC BY-SA 4.0. The [official Colorado Secretary of State's Business Intelligence Center](https://coloradosos.gov/pubs/BIC/home.html) publishes the CDOT OTIS datasets separately as Public Domain (dataset-level metadata `licenseId=PUBLIC_DOMAIN`): [Local](https://data.colorado.gov/Transportation/Local-Roads-in-Colorado/um6e-nrs6), [Major](https://data.colorado.gov/Transportation/Major-Roads-in-Colorado/ah2h-6fx9), [Highways](https://data.colorado.gov/Transportation/Highways-in-Colorado/phvc-rwei). The published source counts and the original November 29 catalog counts agree exactly (183,137; 43,464; 81,592). In deterministic samples (seed 20261129), 1,478 matching OBJECTIDs across these layers have identical WGS84 polyline coordinates (15,766 vertices); source fields used in the build match except a null/empty surface value, both unknown. This is strong evidence of identical source lineage, not full archival byte equivalence. The original terms and PD publication are documented together; ODbL remains applicable to the combined OpenStreetMap-derived database. No claim is made that CC BY-SA itself is compatible with ODbL.

Arkansas: the GIS Office's [archived 2002 ACF program statement](https://web.archive.org/web/20021215065744/http://www.gis.state.ar.us/AGIO/AGIO_Projects.htm) explicitly states that centerline data created through its program is public domain. The [2010 completion announcement](https://gis.arkansas.gov/2010/08/20/centerlinescompleted/) identifies the same county-cooperative statewide program; [15 CAR §280-108](https://codeofarrules.arkansas.gov/Rules/Rule?chapterID=76&levelType=section&partID=393&sectionID=10359&subChapterID=99&subPartID=1748&titleID=15) requires free state dissemination with applicable program metadata. The [current exact ACF data page](https://geodata.gis.arkansas.gov/datasets/agio::road-centerline-file/about) displays the portal's Licensing link to [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Its [item metadata](https://www.arcgis.com/sharing/rest/content/items/3c16bf0bbd7547ffb735fa2dba4cdcfc?f=json) itself has a blank license field; the legacy extract predates the current portal revision, and historical rights in every preexisting county source file were not independently verified. The Arkansas GIS Office/GIS Board are credited, modifications identified, source and terms linked. The legacy Arkansas data stays separate from the national data. No license conclusion is asserted for unrelated third-party inputs. NJGIN’s permission for credited derivatives does not relicense any other source.

## What RydAR computes from the data

1. Curve extraction: each curve's polyline, minimum radius over a window, turn angle, road name, road class and surface where the source has one. A record is warnable when its radius at the sharpest point is under 600 ft and at least 50 ft, it has no quality flags, it is not a closed loop, and its road class is not private or a ramp (`data/state-manifest.json`, `canWarn` in `ios/RydAR/TripEngine.swift`).
2. The suggested speed, V = √(15R(e + f)), with f lower for unpaved roads and low tread. No posted limit or sign is read.
3. Lossless packing into `us.rydu` (197.7 MB; release `data-us-exact-v1`, SHA-256 `d928ca8ed16a751e18a4a6f7cdfe90dc16f2cc056193f9dc2e87ed0dab2af617`). Radii are stored bit for bit because the warning threshold is continuous ([offline US](OFFLINE_US.md)).
4. On the phone: matching GPS fixes to curves, cue timing and grouping, the v3 forecast and recap. No server is involved.

## Coverage words

Use these terms consistently. The candidate's Curve Brief does not yet tell them apart on screen (see [release status](RELEASE_STATUS.md)).

- **No coverage:** outside the curve-data outlines (outside the United States, or offshore). During a trip the app says "Outside road data coverage. Curve warnings paused." Home blocks Start trip there.
- **Unknown:** inside coverage, but the road has no curve record. The source may have no curve there, the road may be new or missing from the sources, or a curve may have been dropped by the build. RydAR stays silent and cannot tell you which.
- **Private:** the record's road class says private. RydAR never warns on it (`canWarn`). Ramps and closed loops are excluded the same way, as are curves under 50 ft radius, which includes the tightest hairpins.

## Licenses in this repository

| Part | License |
|---|---|
| Source code, scripts, docs | [Apache 2.0](../LICENSE) |
| National road data (`us.rydu`, `web/public/data/curves/`, hosted Hugging Face tiles) | ODbL 1.0 obligations apply to the OpenStreetMap-derived database, plus the TIGER/Line, HPMS and agency terms above. Apache 2.0 does not cover them. Each record's source agency is not stored in these files. |
| Arkansas legacy data (`ios/RydAR/curves.sqlite`, `curves.rydc`, `ArkansasCounties.json`, `data/arkansas-public-map/`, `web/public/data/curves/AR.json.gz`, the Arkansas part of the hosted tiles, `ios/RydAR/DemoRoutes/shaffer-rd-two-bends.gpx`) | Arkansas GIS Office centerlines. The publisher’s ACF program identifies program-created centerline data as public domain, and the current portal links CC BY 4.0; individual item metadata is blank. RydAR credits the source and notes the historical scope limitation above. Apache 2.0 does not cover them. |
| Cleared-only camera model (`ios/DashModels/RoadSurfaceCleared.mlpackage`), not in any app target | Trained only on RTK, RTK-Q, Seasons (CC BY 4.0), Loudoun gravel (MIT) and weather-adverse road data (Apache 2.0), with a MobileNetV4 backbone (Apache 2.0). [Credits](camera-model-credits.md). |
| Camera model weights (`RoadSurfaceV2.mlpackage`, `RoadSurface.mlpackage`) trained with RSCD | CC BY-NC, non-commercial. Written permission from Dr. Tong Zhao (2026-12-01) covers the free RydAR app only. [Model notice](../ios/RydAR/MODEL_NOTICE.md), [credits](camera-model-credits.md). |
| BendAhead research weights (`ml/bendahead`) | Not committed. Argoverse 2 data terms (CC BY-NC-SA 4.0 as recorded); research only, not in the app. |
| Argoverse 2, RSCD and other training data | Not redistributed here. See [dataset terms](results/datasets.md). |

If you fork RydAR for a commercial product, the Apache 2.0 license lets you reuse the code, but not the RSCD-trained weights, and you must meet the ODbL and agency terms for any road data you redistribute.
