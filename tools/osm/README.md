# OpenStreetMap curve pipeline (any US state)

Generalizes the Arkansas build (`tools/build_arkansas.py`, Arkansas GIS Office centerlines) to
OpenStreetMap, so any state can be built the same way. Curve detection is not re-implemented:
`build_state.py` imports `build_chains` and `detect` from `tools/build_curves.py` and the
quality-flag rules and sqlite schema from `tools/build_arkansas.py`.

```
python3 -m venv venv && venv/bin/pip install geopandas shapely pyproj pyogrio numpy pandas requests
python3 tools/osm/download.py --boundaries          # Census 2023 county/state outlines
python3 tools/osm/build_state.py AR                 # one state -> ~/.capy/work/ws3/records/AR.sqlite
python3 tools/osm/validate_arkansas.py              # OSM Arkansas vs the shipped GIS curves
python3 tools/osm/run_all.py                        # all 50 states + DC, resumable, one process per state
python3 tools/osm/make_packs.py                     # records -> packs (provisional sqlite format)
python3 tools/osm/make_manifest.py                  # data/state-manifest.json
python3 tools/osm/report.py                         # docs/results/nationwide-osm.{md,json}
```

Work files live in `~/.capy/work/ws3` (override by editing `download.WORK`): `pbf/` extracts, `records/`
per-state records, `packs/`. Nothing there is committed.

## Stages

1. **Download** (`download.py`). `https://download.geofabrik.de/north-america/us/<state>-latest.osm.pbf`,
   resumable (HTTP Range), with the extract's Last-Modified date and sha256 recorded beside it.
2. **Extract** (`build_state.py: read_highways`). GDAL's OSM driver through pyogrio reads the `lines` layer
   filtered to the included highway classes. It is C++, streams the file, and spills its node index to disk,
   so no state needs more than the 6.5 GB peak California used (`peak_rss_mb` is in each state's stats).
3. **Chain at nodes.** Ways with the same (class, surface, design, name-or-ref) are merged by
   `shapely.line_merge` where they share an identical node coordinate and only that way pair meets there
   (degree-2 nodes). Junctions of three or more ways end a chain. This mirrors how the Arkansas build merges
   county segments. Ways are projected to the UTM zone of their first node before chaining, so a chain is
   never split by projection distortion except on a zone boundary.
4. **Detect.** `bc.detect`: 5 m resampling, Menger curvature over a 40 m window, 3-sample smoothing, a
   stretch is a curve when R is under 600 ft for at least 30 m. Same code as the Arkansas build.
5. **Assign.** Each curve belongs to the state and county containing its sharpest point (Census 2023
   500k cartographic boundaries; a point just off a generalized outline snaps to the nearest county within 2 km).
   A curve in the extract's border margin that belongs to a neighbor is dropped here and kept by the
   neighbor's own build, so no curve is counted twice. A road cut at the extract edge can lose a curve
   within a few tens of meters of that edge.
6. **Write.** One sqlite per state with exactly the app's `curves` schema (plus a `curve_extra` table with
   OSM way id, county FIPS, surface source). `osm_maxspeed` is filled from the nearest way within 30 m.
7. **Pack / manifest** (`make_packs.py`, `make_manifest.py`). See "Pack format" below.

## Highway classes

Included: `motorway trunk primary secondary tertiary unclassified residential living_street track` and the
`*_link` ramps of the first five.

| class | why |
|---|---|
| motorway, trunk, primary, secondary, tertiary | the road network riders drive for pleasure and on commutes; the GIS layer's State/Federal/County arterials |
| unclassified, residential | this is where rural county roads and small-town streets live in OSM (OSM has no "county road" class); the GIS layer's County and Municipal classes match these |
| living_street | residential streets with a legal speed limit; few curves, kept for completeness |
| track | forest and farm roads, mostly gravel or dirt. Included because unpaved curves are the product's main risk; they are 20% of Arkansas OSM curves and mostly absent from the GIS inventory (see results) |
| `*_link` | ramps. Flagged `ramp_circle_connector` (as in the Arkansas build), so the app does not warn from them |

Excluded: `service` (parking aisles and driveways, would add many false curves), `road` (unclassified
mapping stub), `path`, `footway`, `cycleway`, `bridleway`, `steps`, `pedestrian`, `busway`, `raceway`, `proposed`,
`construction`, and any way tagged `area=yes`.

## Tag mapping

- **Surface** (`surface` tag, first value if several): the same paved/unpaved word lists the earlier OSM
  analysis in `build_curves.py` used (`PAVED`, `UNPAVED`). No tag: motorway, trunk, primary, secondary and
  their links are `paved`, `track` is `unpaved`, everything else is `unknown`. The app reads unknown as
  unpaved (lower advisory speed), so an untagged road never gets the paved friction value by guess. The
  Arkansas comparison is why: of untagged residential roads that matched a GIS curve, 44% are unpaved in
  the GIS data (tertiary 25%, secondary and above 0.2%).
- **Road class**: the OSM `highway` value goes in `rd_class`.
- **Design**: `*_link` -> Ramp, `junction=roundabout|circular` -> Roundabout, one-way motorway/trunk/primary
  -> Dual Carriageway, otherwise Single Carriageway. Ramp and Roundabout carry the `ramp_circle_connector` flag.
- **Name**: `name`, else `ref`.
- **maxspeed**: raw tag text of the nearest way, stored in `osm_maxspeed` (not parsed).

## Pack format

`make_packs.py` writes a provisional "sqlite" pack: the app's schema restricted to the rows the app
queries (`quality_flags = '' AND closed_loop = 0 AND radius_ft >= 50`). Workstream 1's compact format will
replace `write_pack`; the manifest step only reads `<ST>.pack.json`, so swapping the writer is a one-command rerun.
