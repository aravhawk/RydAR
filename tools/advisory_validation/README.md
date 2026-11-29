# Advisory-sign validation

RydAR speaks a suggested curve speed computed from the curve's radius (see `advisorySpeedMPH` in
`ios/RydAR/Screening.swift`). This tool checks that number against the advisory speed
posted on real curve-warning signs: for each sign you photograph, it finds the curve in
`ios/RydAR/curves.sqlite`, computes what the app would say with the shipped radius (old) and with the robust fit
from `tools/radius_fit.py` (new), and reports how close each is to the sign.

No real field data is in the repository yet. `example_signs_FAKE.csv` is invented (its first lines say so, and any
report built from it carries a "SYNTHETIC EXAMPLE DATA" banner). Do not quote numbers from it.

## Logging signs in the app (no photo needed)

Settings > Field validation > "Log a posted advisory sign" lets a volunteer log a sign without taking a photo. Stand within about 20 m of the sign, face the direction of travel toward the curve, pick the number on the plaque, add a note if useful, and tap "Log this sign". The app stores the latitude, longitude, compass heading, the number and the note on the iPhone only. "Export CSV" opens the share sheet with `rydar-signs.csv`, which has the same columns as `template.csv`:

```
lat,lon,advisory_mph,photo_filename,heading,notes
```

`photo_filename` holds `app-log-0001`, `app-log-0002` and so on. These are row ids for the report, not files, and no photo exists for those rows. Run the CSV through `validate.py` exactly as in the Steps below, skipping the `exif_extract.py` step. `example_app_export.csv` shows the format, and `tools/tests/test_sign_log_csv.py` checks that the app's exporter and `validate.py` stay compatible. Because there is no photo, anyone checking the data later cannot re-read the sign, so type the number carefully and use the notes for anything odd. Log entries are removed by "Reset all data" in Settings.

## What the team should capture

One photo per posted advisory-speed sign (the yellow curve warning with the speed plaque under it).

1. Stand where a driver sees the sign face, on the shoulder or in a safe pull-off. Do not stop in a travel lane.
2. Point the camera along the direction of travel, toward the sign, so the phone's compass heading is the
   driving direction. Get the whole sign and its plaque in frame and readable.
3. Location Services must be on for the Camera app (Settings > Privacy & Security > Location Services > Camera >
   While Using). Without it the photo has no GPS.
4. Format: Settings > Camera > Formats > Most Compatible makes JPEGs. HEIC also works if you run
   `pip install pillow-heif`.
5. Wait a few seconds after arriving so the GPS fix settles. Stand within about 20 m of the sign. Phone GPS is
   good to roughly 5 m in the open and worse under trees.
6. Optional but useful: name the file with the number, for example `sign_0007_25mph.jpg`, and use
   `--advisory-from-name`; otherwise type the number into the CSV yourself.
7. Note anything odd (sign for the other direction, advisory covers a reverse curve or a winding road, ramp sign, construction).
   Aim for at least 30 signs; with fewer, agreement percentages are too coarse to mean much (30 signs gives a 95% interval of
   roughly plus or minus 15 to 18 percentage points on an agreement rate).

Photos contain your location. Keep them out of git; commit only the CSV if you are comfortable sharing the positions.

## Steps

```bash
pip install numpy pillow                       # numpy and Pillow are all the tool needs
# 1. pull lat, lon and heading out of the photos
python3 tools/advisory_validation/exif_extract.py ~/sign_photos -o signs.csv --advisory-from-name
# 2. open signs.csv, fill in advisory_mph where blank, fix any row with a note
# 3. validate
python3 tools/advisory_validation/validate.py signs.csv --db ios/RydAR/curves.sqlite --out-dir validation_out
```

Outputs in `validation_out/`: `report.md` (summary table and per-sign table), `report.csv` (one row per sign with the matched
curve, distance, radii, both speeds and errors), `summary.json`.

## CSV columns

| column | required | meaning |
|---|---|---|
| lat, lon | yes | decimal degrees of the sign (EXIF does this) |
| advisory_mph | yes | the number on the plaque |
| photo_filename | for real data | evidence photo |
| heading | no | degrees clockwise from true north, direction of travel; `direction` is accepted as an alias and may be a compass word such as NE |
| notes | no | free text; `--only-notes REGEX` filters on it |

`template.csv` is the empty header row. Lines starting with # are comments.

## How a sign is matched to a curve

* Candidates are curves within `--max-dist` metres (default 120) of the sign. Signs normally stand 30 to 100 m before the curve.
* With a heading, a curve must run along the heading (within `--heading-tol`, default 50 degrees, either way along the
  road) and lie ahead of the sign, or be within 15 m of it. This rejects crossing roads and curves behind you.
* The nearest candidate wins. If another curve is within `--ambiguity` metres (default 30) of that distance the sign is marked
  ambiguous. Ambiguous, unmatched and unreadable signs are listed but left out of the agreement numbers, so look at them by hand.

## How to read the report

Error is RydAR minus the sign, in mph; negative means RydAR says slower than the sign. The agreement rows give exact,
within 5 mph and within 10 mph rates plus mean, median and mean absolute error, for the old and new radius on the same signs.
Two honest limits: posted advisory speeds are set from ball-bank tests and engineering judgement, not from a radius
formula, and RydAR deliberately uses a conservative friction and adverse-superelevation assumption (e = -0.02), so a
constant negative offset is expected. Compare old against new on the same signs rather than reading either against
zero. The database only holds curves under 600 ft radius that are at least 30 m long, so signs for gentler curves will
not match anything.

## Public data

`fetch_osm_advisory.py` pulls the OpenStreetMap nodes tagged `maxspeed:advisory` for Arkansas (ODbL; the extract is in `data/`).
These are volunteer-mapped, not field-verified, and include ramp and intersection advisories, so treat results as indicative.
The numbers computed from it are in `docs/results/ws2-radius-accuracy.md`.

## Real posted advisories from New Zealand (Kaggle)

`nz_cas_validation.py` checks the radius estimators against real posted curve advisory speeds from the NZTA Crash Analysis System
(Kaggle `maryamrahmani/crash-analysis-system-cas-data-new-zealand`, CC BY 4.0, 256 MB, not in the repo) with OpenStreetMap geometry. The per-site
results are committed as `docs/results/ws2-nz-cas-sites.csv`. Details and caveats are in the module docstring and the results doc.

## Tests

`python3 -m pytest tools/tests -q` (needs numpy, pytest, Pillow, and geopandas for the builder tests).
