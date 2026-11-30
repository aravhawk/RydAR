# Arkansas warning continuity

**Release decision:** Arkansas stays on the unchanged bundled store. National RYDU contains 49 states plus DC, not Arkansas; the app uses both stores without merging their warning candidates. The experimental Arkansas overlay is off. The release does not apply an Arkansas ID migration: legacy keys in `trip_passes` and `curve_memory` are unchanged, and `approach_memory` is keyed by context, not by curve ID.

## Match and replay

The shipped SQLite has 168,357 rows, of which 153,309 pass the app's static warning eligibility check. The evaluation union has 414,837 rows and 190,881 warnable rows. The Arkansas-specific comparison projects into EPSG:5070 and tests for at least 50% of the shipped line within 15 m of a candidate, with an end-to-end chord difference of at most 30° modulo 180°. Reverse polylines are eligible matches. A close parallel road can satisfy that spatial test, so a match is not proof of identity. In the raw union, 151,493 warnable shipped rows had a candidate and 1,816 did not. The matcher classified 5 as coincident at 0.1 m vertex precision, 151,170 as at least 90% covered by one candidate, 40 as split, and 278 as partially covered. Of the 1,816 unmatched rows, 581 had no union curve within 120 m. The 147,581 same-ID, byte-identical rows in the earlier report are a comparison with the **live legacy build**, not with this union.

The Swift replay drives each shipped warnable line in both directions at 8, 13, 18 and 24 m/s, with one fix per second and real neighboring candidates. Replays start with fresh PassLog history. Across 153,309 curves, the legacy engine emitted a warning for the target on 880,157 tested approaches; 1,393 curves did not exercise a warning at these speeds. The tables classify the first targeted legacy warning by the closest new spoken event within 12 fixes. That event can belong to a nearby curve, so an apparently identical event does not prove the same target warned. The test is a lower bound on disruptions and is sufficient to reject the overlay.

| Worst observed result per shipped curve | Raw conflated union | Shipped warnable rows + deduplicated additions | Full rerun with 60 m exclusion |
|---|---:|---:|---:|
| Same spoken line at same fix | 91,735 | 149,408 | 150,865 |
| Same line within one fix | 27,840 | 125 | 121 |
| Parsed numeric difference of 1 mph | 9,275 | 175 | 128 |
| Other changed line | 7,994 | 499 | 195 |
| Warning moved by more than one fix | 8,186 | 1,171 | 312 |
| At least one approach without a warning within 12 fixes | 6,886 | 538 | 295 |
| Legacy warning not exercised | 1,393 | 1,393 | 1,393 |

The shipped-first evaluation retains all 153,309 shipped warnable rows unchanged. It removes union warnable rows where at least half their length is within 15 m of the shipped warnable set. The resulting 417,421 rows still leave 959 tested approaches without a warning near the legacy event. For 19 curves every exercised approach was silent. Retaining a row does not ensure a warning: added candidates can win matching, change what the engine groups into a series advisory, or affect the timing of the original target.

Suppressing 1,186 additional warnable union rows within 60 m of 2,130 contested shipped curves still left 295 curves with at least one silent approach. The full rerun reproduced the subset result: of 880,157 exercised approaches, 384 went silent near the legacy event and 2,406 differed in total. Some competing curves are farther away along the run-up. No fixed-distance suppression has passed the gate, and even identical indices or nearly identical radii cannot rule out a different series advisory. The app uses no Arkansas overlay.

## Exact legacy encoding cost (measurement only)

`python -I tools/sources/ar_legacy_size.py ios/RydAR/curves.sqlite` measures an optional allowance for legacy IDs and vertex exceptions, not the size of an Arkansas RYDU. The measured streams store length-prefixed UTF-8 IDs and delta-indexed original IEEE-754 binary64 values for coordinates that do not match reconstruction on the RYDU 1e−5° grid. Both streams are DEFLATE-compressed and round-tripped against the shipped values, bit for bit for coordinates.

| Payload | Bytes |
|---|---:|
| 153,309 original IDs | 459,775 |
| 245,219 coordinate scalars across 10,692 curves | 1,317,931 |
| Two stream lengths | 8 |
| **Additional payload** | **1,777,714 (11.60 B per shipped warnable curve)** |

This is incremental to the ordinary Arkansas RYDU curve payload. It neither subtracts any standard ID fields the replacement might eliminate nor includes an index to support block-local access. It was not integrated or shipped.
