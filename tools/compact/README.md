# RYDC: compact curve pack

A RYDC file replaces the 89 MB `curves.sqlite` road table on the phone. Every curve is stored as
a quantised start point plus a chain of constant-curvature arcs. The phone rebuilds the
polyline from those parameters. The format is **settled at version 1**: workstream 3
(nationwide OSM) can build every state with `rydc.build_pack`.

```python
import sys; sys.path.insert(0, "tools/compact")
import rydc
stats = rydc.build_pack(records, "out/ar.rydc", tol_m=0.5, workers=4)   # records: iterable of dicts
pack  = rydc.read_pack("out/ar.rydc")                                   # reference decoder
for curve in pack.curves(): ...
```

CLI for the Arkansas file: `python3 tools/compact/build_from_sqlite.py ios/RydAR/curves.sqlite ios/RydAR/curves.rydc`.

## Record schema (input to `build_pack`)

| key | type | used for |
|---|---|---|
| `id` | str | **must** match `<group>-<int>-<int>` (no zero padding on the ints). Stored as group index + two integers, so the text id the app writes to the pass log is reproduced byte-for-byte. For other states pick a group prefix that is unique per county (e.g. `05007`) |
| `county` | str | county name shown on the map; one `(prefix, county)` pair per group |
| `road_name` | str | dictionary-coded; search and "same road" grouping in `TripMatcher` |
| `surface` | str | any raw GIS label. Normalised with the same rules as `roadSurface(from:)` and stored as 1 bit |
| `radius_ft` | float | stored as uint16 x 0.01 ft. Chosen so every spoken advisory (5 surface/tread friction combos), radius band, `%.0f ft` and `%.0f m` label is unchanged |
| `deflection_deg` | float | stored as the integer the map prints (`%.0f`) |
| `rd_class`, `rd_design`, `closed_loop`, `quality_flags` | | only to apply the app's `canWarn` rule. Curves that fail it are dropped (the app never scores, draws or searches them). `keep_unwarnable=True` is not supported by the reader |
| `lat`, `lon` | float | the curve marker. Stored as an 8 bit fraction of path length, so it must lie on the line |
| `coordinates` | [[lon, lat], ...] | the polyline, about 5 m vertex spacing |

Not stored because no app code reads them: `length_m`, `turn_dir`, `osm_maxspeed`, the four bbox
columns (recomputed from the decoded line), `rd_class` / `rd_design` text.

## Layout (little endian, version 1)

```
0   header 64 B: "RYDC", u8 version, u8 posBits=14, u8 headingBits=10, u8 markerBits=8,
              u16 tile (1e-4 deg, 200 = 0.02), u16 groups, u32 curves, u32 tiles, u32 names,
              u32 maxExtLat, u32 maxExtLon (micro-degrees: largest start-to-vertex offset),
              u32 lenUnit(mm)=250, u32 turnUnit(mdeg)=100, u32 radiusUnit(mft)=10,
              4 x u32 section offsets (groups, names, tile directory, tile data)
groups  per group: varint+utf8 prefix, varint+utf8 county, i32 minLat, maxLat, minLon, maxLon (1e-6 deg), u32 count
names   per name: varint len + utf8, in order of first appearance in tile order
tiledir bit stream (below), one entry per non-empty 0.02 degree tile, ascending key
tiles   one byte-aligned bit stream per tile, back to back; entry gives its length
```

Bit coding: `eg(v,k)` is Exp-Golomb order k, `zz` is zig-zag then `eg`. Bits are MSB first.

Tile directory entry: `eg(key - prevKey, 4)`, `eg(count-1)`, `eg(byteLength, 4)`,
`eg(newNames)`, `zz(dGroup)`, `zz(dA, 4)`, `zz(dB, 4)` where the last three are the first curve's id
relative to the previous tile's first curve. `key = latIdx << 16 | lonIdx`, `latIdx = floor((lat+90)/0.02)`,
`lonIdx = floor((lon+180)/0.02)`. A curve lives in the tile of its start point.

Curve record (tile order, sorted by group, a, b):

1. id: first curve of the tile comes from the directory; later ones `zz(dGroup) zz(dA) zz(dB)`.
2. name: `eg(0)` same as previous curve in the tile, `eg(1)` next new name (index = nameBase + newSoFar; nameBase is the running sum of `newNames`), else `eg(index+2)`.
3. `bits(14)` start lat offset, `bits(14)` start lon offset in the tile (cell / 16384, about 0.07 m).
4. `bits(10)` start heading (compass, 360/1024 deg), `bits(1)` paved, `bits(16)` radius, `bits(9)` deflection, `bits(8)` marker fraction.
5. `eg(pieces-1)`, then per piece `eg(length/0.25 m, 3)`, `zz(turn/0.1 deg, 3)`.

A piece of length 0 is a corner: it turns the heading by the stored angle and moves nothing. The encoder emits corner + straight only where no tangent-continuous arc reaches a source vertex within tolerance (kinked source lines).

Geometry: each piece is a circular arc starting at the running position and heading, with the
given length and total turn (turn 0 is a straight). The decoder emits a vertex every
`round(length/5)` equal steps, which lands on the source's 5 m vertices. Local metres use
111,320 m/deg latitude and 111,320 cos(start lat) m/deg longitude. The encoder runs closed-loop
against the decoder state, so quantisation error does not accumulate: every piece is solved
(closed form) to end on a real source vertex, and the greedy fit takes the farthest vertex whose
chord-to-arc deviation (both directions) stays under `tol_m`.

Tile lookup: for a query box, expand by (maxExtLat, maxExtLon) to catch curves that start in a
neighbouring tile, binary-search each covered tile key in the directory, decode its curves,
then test the decoded bounding box exactly.

## Why a custom binary and not SQLite BLOBs

SQLite adds a rowid, a record header, a page-fill overhead and the B-tree for every row; a
per-row BLOB design needs a second index table for tiles. The custom file is one mmap-able
blob, needs no SQLite on the read path, and the Swift reader is one file (CompactCurveStore.swift). The size
numbers are in docs/results/ws1-compact-format.md.

## Tests

`python3 -m unittest discover -s tools/compact -p "test_*.py"`
