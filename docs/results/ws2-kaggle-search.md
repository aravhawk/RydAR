# WS2: Kaggle search record

Searched with the Kaggle MCP (`searchDatasets`, group Public, sorted by relevance, 8 results per query) on 2026-11-28. Queries: curve advisory speed; advisory speed sign; road curve radius; road curvature speed; curve warning sign; road geometry speed limit; horizontal curve crash speed; highway geometry design speed; road segment curvature; traffic signs speed limit gps; OpenStreetMap roads maxspeed; vehicle speed curve telemetry.

Only titles, subtitles, licences and sizes were read for the datasets below, except the first, which was downloaded and profiled.

| Dataset slug | Licence | Used? | Reason |
|---|---|---|---|
| maryamrahmani/crash-analysis-system-cas-data-new-zealand | CC BY 4.0 | **Yes** | NZTA Crash Analysis System, 913,464 rows, `advisorySpeed` (km/h) present on 36,119 with crash coordinates (NZTM). Real posted advisory speeds with locations: usable as ground truth. See section 5 of `ws2-radius-accuracy.md`. Downloaded file: `Crash_Analysis_System_(CAS)_data_may_2026.csv` (256 MB, kept outside the repo). The original source is the NZTA open data release, also CC BY 4.0. |
| chetanmittal033/road-accident-dataset, ianktoo/simulated-roads-accident-data, colabsss/connected-vehicle-traffic-safety-data, zara2099/* , afsanehm/simulated-driving-data | CC0 / MIT | No | Accident tables or synthetic/simulated driving data; no posted advisory speed or road geometry. |
| splacorn/speed-limits-in-nyc-taxi-playground-challenge | CC0 | No | Speed limits for NYC roads, not curve advisory speeds. |
| mexwell/czech-vehicle-speed-dataset | CC BY 4.0 | No | Generated speed profiles for GPS trips, not posted signs. |
| imtkaggleteam/major-roads-australia, helenkwok/hk-roads | CC BY 4.0 / other | No | Road geometry only, no advisory speeds. |
| musfiqurtuhin/bangladeshi-traffic-signs-btsr-13, khnhvinhlu/vietnamese-traffic-sign | CC BY-SA 4.0 / unknown | No | Sign images for other countries, no locations tied to curves. |
| tudoropr/does-live-rerouting-beat-traffic-jams | ODbL | No | Traffic simulation. |

Not found: any Kaggle dataset of Arkansas or US curve advisory-speed signs with locations. A relevance-ranked first page of 8 results per query is not an exhaustive search of Kaggle.

Limits of the CAS data as ground truth: the advisory speed is recorded for the crash site, which is somewhere along the curve; one advisory can cover a reverse curve or a series; NZ advisory speeds are set from ball-bank surveys in km/h; the road geometry comes from OpenStreetMap, a different source from the Arkansas GIS centerlines that the app's database uses.
