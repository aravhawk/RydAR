# WS10: conflated union road network and curves, 50 states + DC

Generated 2026-11-30T03:26:57Z by `python3 tools/sources/report.py` from `data/sources/results/<ST>.json`. Machine-readable copy: `authoritative-road-inventories.json`.

States built: 24 of 51. Missing: CA, MS, MT, NE, NV, NH, NJ, NM, NY, NC, ND, OH, OK, OR, PA, RI, SC, SD, TN, TX, UT, VT, VA, WA, WV, WI, WY.

Totals for these records: 7,402,332 curves, 3,514,199 warnable (official 1,001,702, HPMS 496,190, OSM 1,342,347, other layers including TIGER 673,960). WS11 builds the packs from the records.

## Conflation rules

Configured official centerlines take priority. The per-state source table lists the other layers actually used, including Census TIGER/Line 2025 roads (public domain) where available. HPMS-primary states rank the denser of HPMS and OSM first. Every road of every layer is sampled every 30 m; a sample is covered when a road already kept lies within 15 m and its direction agrees within 30 degrees (direction only, so opposite-direction duplicates and the twin carriageways of divided roads along a kept road count as covered). A way with no covered sample is kept whole, a fully covered way is dropped, and a partly covered way keeps only its uncovered runs of at least 60 m (runs extend half a step into the covered part so pieces still join). Official layers always rank ahead of derived ones; among HPMS and OSM, ways whose mean vertex spacing is above 25 m (the detector's sparse flag) rank after the dense ways of every derived layer. Unknown surface is filled from every layer (HPMS surface overrides an OSM tag on OSM-geometry ways). The curve detector then runs on the conflated network, and each curve carries its road's layer in `curve_extra.source`.

## Per-state table

Warnable = the app's canWarn rule (no quality flag, not a closed loop, radius at least 50 ft, road class not private or ramp, design not a ramp). Recall columns use the Arkansas match rule (at least 50% of a curve's length within 15 m of the other build's curves) on eligible curves of both builds: "recall of single" is the share of the previous single-source build's eligible curves also found in the union; "recall of OSM" the same against an OSM-only build (validation states only). "Km covered" is the share of each layer's road length that the union covers (kept or covered by a higher-ranked road).

| state | tier | primary | redistribution | build s | curves | warnable | official | HPMS | OSM-only | single-source warnable | OSM warnable | recall of single % | recall of OSM % | km covered % | vert/km | radius med % vs OSM | surface known % |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| AL | B | hpms | allowed | 673 | 444,249 | 228,693 | - | 161,204 | 53,593 | 168,501 | 163,497 | 97.8 | 82.5 | hpms 100.0, osm 99.4, tiger 99.3 | 42.0 | 2.0 | 31.7 |
| AK | A | akdot_road_surface | allowed | 694 | 80,678 | 37,918 | 23,167 | - | 11,717 | 36,239 | 19,651 | 97.0 | 85.6 | official 100.0, osm 99.58, tiger 99.36 | 43.5 | 0.0 | 81.6 |
| AZ | B | hpms | unclear | 478 | 628,653 | 247,798 | - | 32,707 | 121,167 | 35,633 | 145,386 | 94.7 | 91.2 | hpms 99.96, osm 99.61, tiger 99.1 | 26.5 | 0.0 | 67.4 |
| AR | A | arkansas_acf | unclear | 554 | 414,837 | 190,881 | 153,063 | - | 16,085 | 153,176 | 77,157 | 99.8 | 73.5 | official 100.0, osm 99.37, tiger 99.5 | 33.7 | 2.5 | 68.1 |
| CO | A | cdot_roads | allowed | 435 | 626,296 | 277,378 | 114,522 | - | 89,401 | 114,522 | 169,790 | 100.0 | 79.3 | official 100.0, osm 99.61, tiger 99.39 | 28.5 | 0.0 | 73.1 |
| CT | A | hpms | unclear | 275 | 106,365 | 76,130 | - | 46,617 | 18,187 | 50,381 | 46,328 | 96.5 | 88.1 | hpms 100.0, osm 99.26, tiger 98.95 | 50.8 | 1.6 | 74.2 |
| DE | A | hpms | unclear | 29 | 24,935 | 16,948 | - | 8,801 | 6,100 | 9,619 | 13,334 | 88.0 | 87.3 | hpms 100.0, osm 99.02, tiger 98.9 | 40.7 | 0.5 | 49.6 |
| DC | A | ddot_roadway_block | allowed | 5 | 1,860 | 1,529 | 1,438 | - | 66 | 1,438 | 1,360 | 100.0 | 82.9 | official 100.0, osm 99.05, tiger 99.48 | 102.5 | 1.6 | 100.0 |
| FL | B | hpms | unclear | 1,598 | 503,756 | 221,267 | - | 2,578 | 164,812 | 14,040 | 177,989 | 62.4 | 94.9 | osm 99.92, hpms 99.32, tiger 99.23 | 27.1 | 0.0 | 35.0 |
| GA | B | hpms | allowed | 1,079 | 558,342 | 279,513 | - | 140,694 | 81,259 | 152,666 | 175,639 | 95.2 | 83.2 | hpms 100.0, osm 99.39, tiger 99.31 | 33.5 | 0.2 | 33.3 |
| HI | B | hpms | allowed | 182 | 48,275 | 24,731 | - | 10,115 | 8,416 | 11,050 | 16,547 | 93.1 | 88.8 | hpms 97.02, osm 97.89, tiger 97.18 | 45.0 | 0.3 | 52.9 |
| ID | A | hpms | unclear | 476 | 644,325 | 310,872 | - | 1,065 | 285,235 | 311,384 | 312,122 | 94.3 | 93.8 | county 100.0, osm 99.96, hpms 99.79 | 30.6 | 0.0 | 83.1 |
| IL | A | hpms | allowed | 382 | 252,669 | 133,196 | - | 9,014 | 89,959 | 48,957 | 100,123 | 68.8 | 94.2 | osm 100.0, hpms 99.49, tiger 99.55 | 21.7 | 0.0 | 18.4 |
| IN | A | indot_surface_type | unclear | 284 | 234,502 | 90,408 | 47,313 | - | 22,162 | 47,308 | 81,245 | 100.0 | 54.6 | official 100.0, osm 99.56, tiger 99.57 | 18.8 | 0.9 | 58.7 |
| IA | A | iowadot_road_network | allowed | 327 | 125,652 | 61,934 | 43,097 | - | 11,154 | 43,003 | 39,154 | 99.9 | 75.8 | official 100.0, osm 99.82, tiger 99.83 | 17.1 | 3.5 | 54.7 |
| KS | A | ksdot_road_surface | unclear | 306 | 200,007 | 87,245 | 56,300 | - | 20,546 | 56,299 | 49,747 | 100.0 | 85.0 | official 100.0, osm 99.84, tiger 99.81 | 12.8 | 0.6 | 52.9 |
| KY | A | kytc_all_roads | allowed | 436 | 408,198 | 208,018 | 190,085 | - | 11,957 | 190,085 | 220,932 | 100.0 | 72.9 | official 100.0, osm 99.76, tiger 99.67 | 31.6 | 1.2 | 84.5 |
| LA | A | ladotd_surface_type | unclear | 1,040 | 272,537 | 180,141 | 148,394 | - | 16,981 | 148,392 | 51,941 | 100.0 | 88.3 | official 100.0, osm 99.56, tiger 99.55 | 38.0 | 2.6 | 66.5 |
| ME | A | mdot_public_roads | unclear | 151 | 212,246 | 90,583 | 14,749 | - | 32,586 | 14,749 | 48,759 | 100.0 | 82.6 | official 100.0, osm 99.69, tiger 99.49 | 29.4 | 0.0 | 55.3 |
| MD | B | hpms | allowed | 293 | 196,651 | 135,224 | - | 73,666 | 31,553 | 80,007 | 85,271 | 95.4 | 88.7 | hpms 99.89, osm 99.14, tiger 99.05 | 51.1 | 2.2 | 28.6 |
| MA | A | massdot_road_inventory | allowed | 257 | 192,058 | 124,543 | 110,050 | - | 11,349 | 110,049 | 99,943 | 100.0 | 75.8 | official 100.0, osm 99.47, tiger 99.6 | 58.0 | 1.3 | 63.3 |
| MI | A | mdot_mire_fde | unclear | 1,008 | 430,284 | 156,183 | 99,524 | - | 36,058 | 99,524 | 120,405 | 100.0 | 73.6 | official 100.0, osm 99.66, tiger 99.62 | 21.7 | 0.6 | 75.4 |
| MN | B | hpms | allowed | 345 | 281,351 | 118,793 | - | 8,838 | 66,176 | 31,106 | 71,758 | 65.3 | 94.8 | osm 100.0, hpms 99.6, tiger 99.65 | 17.9 | 0.0 | 50.4 |
| MO | B | hpms | allowed | 726 | 513,606 | 214,273 | - | 891 | 135,828 | 5,426 | 150,083 | 46.1 | 92.8 | osm 99.97, hpms 99.41, tiger 99.51 | 26.8 | 0.0 | 19.4 |

## Tier after conflation

Arkansas level here means surface known on at least 75% of curves, the union covering at least 90% of the HPMS public-road length, at least 15 vertices per km, and redistributable licenses on every input.

At Arkansas level (3): AK, DC, KY.

| state | tier before | what falls short |
|---|---|---|
| AL | B | surface known on only 31.71% of curves |
| AZ | B | surface known on only 67.38% of curves; an input license is unstated (see sources table) |
| AR | A | surface known on only 68.13% of curves; an input license is unstated (see sources table) |
| CO | A | surface known on only 73.08% of curves |
| CT | A | surface known on only 74.22% of curves; an input license is unstated (see sources table) |
| DE | A | surface known on only 49.64% of curves; an input license is unstated (see sources table) |
| FL | B | surface known on only 35.04% of curves; an input license is unstated (see sources table) |
| GA | B | surface known on only 33.29% of curves |
| HI | B | surface known on only 52.92% of curves |
| ID | A | an input license is unstated (see sources table) |
| IL | A | surface known on only 18.36% of curves |
| IN | A | surface known on only 58.68% of curves; an input license is unstated (see sources table) |
| IA | A | surface known on only 54.7% of curves |
| KS | A | surface known on only 52.92% of curves; only 12.75 vertices/km; an input license is unstated (see sources table) |
| LA | A | surface known on only 66.55% of curves; an input license is unstated (see sources table) |
| ME | A | surface known on only 55.31% of curves; an input license is unstated (see sources table) |
| MD | B | surface known on only 28.59% of curves |
| MA | A | surface known on only 63.29% of curves |
| MI | A | an input license is unstated (see sources table) |
| MN | B | surface known on only 50.41% of curves; union covers 63% of HPMS public-road km |
| MO | B | surface known on only 19.39% of curves; union covers 68% of HPMS public-road km |

## Check against official curve inventories

| state | inventory | union curves | inventory curves | union recalled by inventory % | inventory confirmed by union % | radius median abs diff % | within 10% | within 20% |
|---|---|---|---|---|---|---|---|---|
| IA | Iowa DOT RAMS Pathway 2018-2019 Horizontal Curvature (van-measured) | 61,934 | 106,035 | 26.8 | 19.6 | 25.9 | 16.0 | 36.9 |
| KY | KYTC HIS Horizontal Curves (degree of curve, state-maintained system) | 208,018 | 48,569 | 16.6 | 69.5 | 23.4 | 18.3 | 42.2 |
| MO | MoDOT automated horizontal curve inventory (radius assumed feet) | 214,273 | 328,071 | 39.2 | 40.9 | 64.2 | 8.5 | 16.9 |

## Sources, licenses and fallbacks per state

| state | datasets | redistribution | surface fills used |
|---|---|---|---|
| AL | FHWA HPMS 2024 (ARNOLD geometry) (geometry, pd); OpenStreetMap via Geofabrik (surface_tags, odbl); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | allowed | {"surface_from_hpms_tags":{"unknown_before":445623,"filled":26832},"surface_from_osm_tags":{"unknown_before":408244,"filled":38327},"surface_from_tiger_tags":{"unknown_before":369917,"filled":0},"surface_by_class":{"paved_by_class":4697}} |
| AK | akdot_road_surface (geometry, open-attribution); OpenStreetMap via Geofabrik (surface_tags, odbl); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | allowed | {"surface_from_osm_tags":{"unknown_before":28609,"filled":851},"surface_from_tiger_tags":{"unknown_before":27758,"filled":0}} |
| AZ | FHWA HPMS 2024 (ARNOLD geometry) (geometry, pd); adot_travel_surface (surface, unstated); OpenStreetMap via Geofabrik (surface_tags, odbl); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | unclear | {"surface_from_adot_travel_surface":{"unknown_before":478111,"filled":105761,"donor_features":158930,"donor_license":"Disclaimer only, no grant of rights"},"surface_from_hpms_tags":{"unknown_before":565274,"filled":39219},"surface_from_osm_tags":{"unknown_before":372311,"filled":18341},"surface_from_tiger_tags":{"unknown_before":353970,"filled":0},"surface_by_class":{"paved_by_class":131}} |
| AR | arkansas_acf (geometry, unstated); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | unclear | {"surface_from_osm_tags":{"unknown_before":218393,"filled":16152},"surface_from_tiger_tags":{"unknown_before":202241,"filled":0}} |
| CO | cdot_local (geometry, cc-by-sa); cdot_major (geometry, cc-by-sa); cdot_highways (geometry, cc-by-sa); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | allowed | {"surface_from_osm_tags":{"unknown_before":217869,"filled":14428},"surface_from_tiger_tags":{"unknown_before":203441,"filled":0}} |
| CT | FHWA HPMS 2024 (ARNOLD geometry) (geometry, pd); ctdot_lanes (surface, unstated); OpenStreetMap via Geofabrik (surface_tags, odbl); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | unclear | {"surface_from_ctdot_lanes":{"unknown_before":116287,"filled":73978,"donor_features":100321,"donor_license":"Disclaimer only, no license grant"},"surface_from_hpms_tags":{"unknown_before":63629,"filled":3228},"surface_from_osm_tags":{"unknown_before":42304,"filled":1106},"surface_from_tiger_tags":{"unknown_before":41198,"filled":0},"surface_by_class":{"paved_by_class":53}} |
| DE | FHWA HPMS 2024 (ARNOLD geometry) (geometry, pd); deldot_lane_surface (surface, unstated); OpenStreetMap via Geofabrik (surface_tags, odbl); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | unclear | {"surface_from_deldot_lane_surface":{"unknown_before":31726,"filled":7865,"donor_features":60461,"donor_license":"Disclaimer only, no license grant"},"surface_from_hpms_tags":{"unknown_before":31420,"filled":5558},"surface_from_osm_tags":{"unknown_before":23804,"filled":1375},"surface_from_tiger_tags":{"unknown_before":22429,"filled":0},"surface_by_class":{"paved_by_class":23}} |
| DC | ddot_roadway_block (geometry, cc-by); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | allowed | {"surface_from_osm_tags":{"unknown_before":8963,"filled":7118},"surface_from_tiger_tags":{"unknown_before":1845,"filled":0},"surface_by_class":{"paved_by_class":0},"assumed_surface":{"value":"paved","ways":1731}} |
| FL | FHWA HPMS 2024 (ARNOLD geometry) (geometry, pd); fdot_ulrs_gensurface (surface, unstated); OpenStreetMap via Geofabrik (surface_tags, odbl); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | unclear | {"surface_from_fdot_ulrs_gensurface":{"unknown_before":839442,"filled":50622,"donor_features":104273,"donor_license":"Disclaimer only, no license grant"},"surface_from_osm_tags":{"unknown_before":788820,"filled":59404},"surface_from_hpms_tags":{"unknown_before":1083847,"filled":131647},"surface_from_tiger_tags":{"unknown_before":709931,"filled":0},"surface_by_class":{"paved_by_class":725}} |
| GA | FHWA HPMS 2024 (ARNOLD geometry) (geometry, pd); OpenStreetMap via Geofabrik (surface_tags, odbl); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | allowed | {"surface_from_hpms_tags":{"unknown_before":687965,"filled":16827},"surface_from_osm_tags":{"unknown_before":607250,"filled":103162},"surface_from_tiger_tags":{"unknown_before":504088,"filled":0},"surface_by_class":{"paved_by_class":10428}} |
| HI | FHWA HPMS 2024 (ARNOLD geometry) (geometry, pd); OpenStreetMap via Geofabrik (surface_tags, odbl); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | allowed | {"surface_from_hpms_tags":{"unknown_before":52477,"filled":3213},"surface_from_osm_tags":{"unknown_before":44333,"filled":5658},"surface_from_tiger_tags":{"unknown_before":38675,"filled":0},"surface_by_class":{"paved_by_class":108}} |
| ID | FHWA HPMS 2024 (ARNOLD geometry) (geometry, pd); itd_lri_surface (surface, unstated); OpenStreetMap via Geofabrik (surface_tags, odbl); itd_lri_geometry (gap_geometry, unstated); OpenStreetMap via Geofabrik (gap_geometry, odbl) | unclear | {"surface_from_itd_lri_surface":{"unknown_before":118940,"filled":898,"donor_features":22325,"donor_license":"Disclaimer plus attribution, no explicit reuse grant"},"surface_from_county_tags":{"unknown_before":118042,"filled":0},"surface_from_osm_tags":{"unknown_before":118042,"filled":2985},"surface_from_hpms_tags":{"unknown_before":179973,"filled":13043},"surface_by_class":{"paved_by_class":118}} |
| IL | FHWA HPMS 2024 (ARNOLD geometry) (geometry, pd); OpenStreetMap via Geofabrik (surface_tags, odbl); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | allowed | {"surface_from_osm_tags":{"unknown_before":528270,"filled":23205},"surface_from_hpms_tags":{"unknown_before":616739,"filled":49196},"surface_from_tiger_tags":{"unknown_before":479814,"filled":0},"surface_by_class":{"paved_by_class":2270}} |
| IN | indot_surface_type (geometry, unstated); OpenStreetMap via Geofabrik (surface_tags, odbl); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | unclear | {"surface_from_osm_tags":{"unknown_before":164810,"filled":3109},"surface_from_tiger_tags":{"unknown_before":161701,"filled":0}} |
| IA | iowadot_road_network (geometry, cc-by); OpenStreetMap via Geofabrik (surface_tags, odbl); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | allowed | {"surface_from_osm_tags":{"unknown_before":104718,"filled":2995},"surface_from_tiger_tags":{"unknown_before":101723,"filled":0},"surface_by_class":{"paved_by_class":198}} |
| KS | ksdot_road_surface (geometry, unstated); OpenStreetMap via Geofabrik (surface_tags, odbl); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | unclear | {"surface_from_osm_tags":{"unknown_before":158185,"filled":2765},"surface_from_tiger_tags":{"unknown_before":155420,"filled":0}} |
| KY | kytc_all_roads (geometry, pd); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | allowed | {"surface_from_osm_tags":{"unknown_before":102493,"filled":624},"surface_from_tiger_tags":{"unknown_before":101869,"filled":0}} |
| LA | ladotd_surface_type (geometry, unstated); OpenStreetMap via Geofabrik (surface_tags, odbl); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | unclear | {"surface_from_osm_tags":{"unknown_before":152452,"filled":3583},"surface_from_tiger_tags":{"unknown_before":148869,"filled":0}} |
| ME | mdot_public_roads (geometry, unstated); OpenStreetMap via Geofabrik (surface_tags, odbl); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | unclear | {"surface_from_osm_tags":{"unknown_before":133341,"filled":3567},"surface_from_tiger_tags":{"unknown_before":129774,"filled":0}} |
| MD | FHWA HPMS 2024 (ARNOLD geometry) (geometry, pd); OpenStreetMap via Geofabrik (surface_tags, odbl); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | allowed | {"surface_from_hpms_tags":{"unknown_before":271455,"filled":15479},"surface_from_osm_tags":{"unknown_before":237141,"filled":35630},"surface_from_tiger_tags":{"unknown_before":201511,"filled":0},"surface_by_class":{"paved_by_class":2185}} |
| MA | massdot_road_inventory (geometry, pd); OpenStreetMap via Geofabrik (surface_tags, odbl); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | allowed | {"surface_from_osm_tags":{"unknown_before":176954,"filled":24987},"surface_from_tiger_tags":{"unknown_before":151967,"filled":0},"surface_by_class":{"paved_by_class":24}} |
| MI | mdot_mire_fde (geometry, unstated); OpenStreetMap via Geofabrik (surface_tags, odbl); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | unclear | {"surface_from_osm_tags":{"unknown_before":218713,"filled":10474},"surface_from_tiger_tags":{"unknown_before":208239,"filled":0}} |
| MN | FHWA HPMS 2024 (ARNOLD geometry) (geometry, pd); OpenStreetMap via Geofabrik (surface_tags, odbl); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | allowed | {"surface_from_osm_tags":{"unknown_before":312559,"filled":32412},"surface_from_hpms_tags":{"unknown_before":462876,"filled":25653},"surface_from_tiger_tags":{"unknown_before":271634,"filled":0},"surface_by_class":{"paved_by_class":627}} |
| MO | FHWA HPMS 2024 (ARNOLD geometry) (geometry, pd); OpenStreetMap via Geofabrik (surface_tags, odbl); OpenStreetMap via Geofabrik (gap_geometry, odbl); Census TIGER/Line roads 2025 (gap_geometry, pd) | allowed | {"surface_from_osm_tags":{"unknown_before":596104,"filled":28717},"surface_from_hpms_tags":{"unknown_before":671783,"filled":87358},"surface_from_tiger_tags":{"unknown_before":524266,"filled":0},"surface_by_class":{"paved_by_class":354}} |
