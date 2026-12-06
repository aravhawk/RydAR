# WS15: engine and driving context (issue #17: D1, D2, D3, E1, E2, E3, G1, G3)

Branch `conrad/ws15-engine-context`, based on `conrad/integration`. Nothing here was run on a phone or in a car.
The iOS build and every XCTest run on the temporary macOS CI. The decision logic also runs on Linux
(`tools/osm/swiftcheck`, Swift 6.0.3), which is where the measured tables below come from.

## Safety rule, and how it is enforced

No setting, profile, personalization or alert-level feature may raise a suggested speed, delay a warning
against the base engine, or silence a warning the base engine would give. A setting may only make warnings
earlier, more frequent, or more cautious, or change how a warning is delivered, and at least one channel
always remains.

All the speed, lead and threshold changes go through one pure function, `applyEngineContext`
(`ios/RydAR/EngineContext.swift`), called once in `TripMatcher.score`. `EngineContextTests` checks it with
seeded random inputs (20,000 random contexts, 10,000 vehicle comparisons, 10,000 settings comparisons):

* look-ahead is never below the input and never above max(450 m, input);
* suggested low and high speed, and the speed that triggers a warning, are never above the input;
* a warning the input gave is still given, and any speed above the input's trigger still warns;
* any vehicle is never above a car with the same other settings;
* more settings on (wet, dark, a higher alert level) are never less cautious than fewer.

The default context is byte-for-byte the old behavior (checked on 2,000 random inputs).

## Per gap

| Gap | Status | What changed |
|---|---|---|
| D1 vehicle profile | done, factors not field-validated | Car / Truck, RV or towing / Motorcycle. Onboarding section (before the first trip) and a Settings section. Lowers every suggested speed and lengthens the lead. |
| D2 sharp-turn caution | done for the bundled Arkansas data, not for state packs | Plain "Sharp turn ahead. Slow down." for file-flagged hairpins under 50 ft. No number is spoken. Flag `rydar.sharpTurnCaution`, default on. |
| D3 alert level | done | Standard / Early / Extra / Grouped in Settings. |
| E1 weather | done | "Wet road" switch on the drive screen, plus the camera's standing-water or snow reading, lower the advice and add lead. No network. |
| E2 night from the sun | done | Sunrise and sunset computed on the phone; the sun now feeds the learned look-ahead, and darkness adds 1.5 s of lead. |
| E3 GPS lost notice | done | Spoken and haptic once per outage, "restored" is haptic and on screen only. Teen screen shows the real state. |
| G1 leaving coverage | done | Same machine as E3. Spoken and haptic on leaving and on entering, debounced, with a border hysteresis band. |
| G3 wrong-curve protection | partial | Measured false-match rates, a crossing-road guard that ships **off**, and a written design for layer data. The overpass case on the same heading is not solvable without layer data. |

### D1 vehicle profile

| Profile | Speed factor | Lead factor |
|---|---|---|
| Car | 1.00 | 1.00 |
| Truck, RV, towing | 0.84 | 1.30 |
| Motorcycle | 0.90 | 1.25 |

These are **conservative engineering assumptions, not field-validated numbers.** They were derived like this:

* The advisory model is V = sqrt(15 R (e + f)). Speed scales with the square root of the lateral acceleration
  the advice allows. With the model's e of -0.02 to +0.02 and f of 0.15 on pavement, the allowed lateral
  demand is 0.13 g to 0.17 g.
* Truck, RV, towing. Harwood et al., FHWA, *Truck Characteristics for Use in Highway Design and Operation*
  (1990), recommends 0.30 g as the rollover threshold to design for and describes a margin of 0.13 g to 0.20 g
  below it. FHWA's Truck Size and Weight study puts loaded tractor-trailers at 0.3 g to 0.4 g. A tall loaded RV
  or a towed trailer can sit nearer 0.25 g. A factor of 0.84 allows 0.84^2 = 71% of the car's demand (0.17 g
  becomes 0.12 g), which leaves 0.25 - 0.12 = 0.13 g of margin for a 0.25 g vehicle, the same minimum margin
  FHWA keeps for a 0.30 g truck. Lead: FHWA, *Trucking Safely Through Work Zones*, says a loaded 80,000 lb truck
  at 55 mph needs almost 50% more stopping distance than a car. The 12 second base lead already has slack over
  braking time, so the added lead is 30%.
* Motorcycle. The car model's 0.13 g to 0.17 g is only about 8 to 10 degrees of lean, so the factor is **not**
  a lean limit (Rose et al., *Validation of Equations for Motorcycle and Rider Lean on a Curve*, and the TRB
  article *Analysis of Motorcycle and Rider Limits on a Curve* name three limits: friction, geometry, and the
  rider's willingness). FHWA-SA-16-026 (*Motorcycle Road Safety Audit Case
  Studies*) notes the ball-bank method for advisory speeds was developed for four-wheel vehicles. The 10% and
  25% come from what a rider cannot do mid-curve: brake hard while leaning, or absorb gravel, paint, or a wet
  patch. They are judgment, not measurement.
* Reference for the base model's margin: MUTCD 2009 section 2C.08 and FHWA, *Methods for Establishing Advisory
  Speed*, use a 12 degree ball-bank reading at 35 mph and above (about 0.21 g), so the app's 0.13 to 0.17 g is
  already below the sign standard for a car.

Vehicle profiles do not change the speed the passes are recorded against (`baseRange`). A truck's entry
speed is therefore compared with the car range for personalization, which can only make its learned warnings
earlier.

The motorcycle footer tells riders to use Bluetooth audio in a helmet. Phone-only haptics through a pocket or a
bike are unreliable and were not tested.

### D2 sharp-turn caution

Finding: **every** one of the 1,135 curves under 50 ft in the Arkansas file already carries the quality flag
`lt50ft_corner_or_hairpin`, so `canWarn` drops them for the flag before it ever reaches the radius test. The
caution therefore keys on that flag.

```
curve rows in the file: 168,357
numeric path today (canWarn): 153,309 (91.06%)
rows under 50 ft radius: 1,135 (0.67%)
  covered by the sharp-turn caution: 623 (0.37% of all rows)
  left out, closed loop (cul-de-sac or roundabout): 376
  left out, private road, ramp class, or ramp design: 94
  left out, ramp or connector flag: 42
candidates by surface: {'unpaved': 69, 'paved': 288, 'unknown': 266}
candidates also carrying sparse_vertices_gt25m: 315
candidate deflection, min / median / max: 80 / 139 / 269 degrees
```

(`python3 tools/ws15/measure_sharp_turns.py` reproduces this.) A curve qualifies when its flags are only
`lt50ft_corner_or_hairpin` and optionally `sparse_vertices_gt25m`, it is not a closed loop, private road or
ramp (the same screens as `canWarn`, pinned by a test), and it turns at least 60 degrees. It speaks at 15 mph
or more, 15 seconds ahead (longer than the 12 second numeric lead), once per pass, needs the same three-fix
match as the numeric path, never speaks inside the minimum warning distance, and waits a fix if a numeric
warning is playing. It never contains a number. Study-mode muting applies to it like any other prompt.

Replay on real Arkansas data (`SharpTurnReplayTests`):

| measure | value |
|---|---|
| Arkansas curves in the six sampled windows that qualify for the caution | 61 |
| real hairpin drives replayed (both ways, 15 m/s, clean GPS) | 90 |
| drives that got the caution | 90 |
| drives with no caution (already inside the minimum warning distance, or a neighbour took the lock) | 0 |
| median distance to the hairpin when the caution spoke | 189 m |
| ordinary-curve drives replayed (18 m/s) | 240 |
| fixes where flag on and flag off differ on those drives | 2 |
| of those, fixes that are the sharp-turn caution | 2 |
| ordinary drives that picked up a caution from a hairpin beside the route | 2 |

Flag default is **on**: on 240 drives over ordinary curves, the only fixes that differ between flag on and flag
off are the sharp-turn cautions themselves (2 fixes, both from a hairpin next to the route), and a property test
over 150 seeded random scenes says the same for any scene. It adds nothing where the base engine speaks and
nothing for a bend that is not a flagged hairpin.

Limits:

* **State packs do not carry these curves.** RYDC v1 stores only curves that pass `canWarn` (`tools/compact`
  documents that `keep_unwarnable` is unsupported), so the caution only works with the bundled Arkansas
  SQLite file (the default store). Carrying hairpins in a pack needs a format change.
* Even with a format change, OSM hairpins are doubtful: in `docs/results/nationwide-osm.md` only 5% (clean
  hairpin) to 17% (with sparse vertices) of OSM rows under 50 ft match a state-GIS curve. Do not enable the
  caution for OSM packs without ground truth.
* The Arkansas GIS hairpins have not been checked against signs or photos. A "corner" at a junction may be a
  real turn rather than a hairpin; the caution is generic for that reason.

### D3 alert level

| Level | Extra lead | Warn threshold | Spoken advice | Grouping |
|---|---|---|---|---|
| Standard | 0 | 1.00 | 1.00 | 400 m, sharper bend leaves the group |
| Early | +3 s | 1.00 | 1.00 | standard |
| Extra | +6 s | 0.92 | 0.95 | standard |
| Grouped | 0 | 1.00 | 1.00 | 800 m, every bend joins, cue counts them |

There is no "fewer alerts" level, because that would silence a base warning. Grouped keeps each curve in the
cue ("3 curves ahead over the next half mile, keep it under 25"), starts at the same bend as Standard, and
names the lowest advice in the group. A property test over 5,000 random curve lists checks that the grouped
stretch contains every curve of the standard stretch, starts at the same bend, and has an equal or lower limit.

### E1 weather

A wet road (the drive-screen switch or the camera's standing water or snow) multiplies the advice by 0.92 and
adds 2 s of lead. Factor derivation: the model's f of 0.15 is already described as a wet-pavement design
value (`Screening.swift`), so the step is small. A drop of 8% in speed is 15% less lateral demand. The step
is a judgment: it is not derived from a published friction table and not measured. The switch resets at the start and end of every trip, so a stale "wet" never carries over.
If personalization is on, its own 0.95 wet factor also applies, so the two multiply; that can only be more
cautious.

Changes to base behavior to know about: the camera's standing-water reading now also lowers the advice. Before,
it only moved the warning earlier.

### E2 night from the sun

`sunTimes(near:latitude:longitude:)` returns sunrise and sunset from the same solar-position function
`isDarkNow` already used, at the -0.833 degree horizon. `SunTimes` is checked against an independent NOAA
implementation (`tools/ws15/noaa_sun.py`) for Little Rock (June, December), Fairbanks (June) and Sydney
(December) within 4 minutes, and polar day and night return no sunrise or sunset. In the engine, `night` for
the learned look-ahead is now `isDarkNow` (clock night **or** sun down), so it can only call more trips dark,
and darkness adds 1.5 s of lead. Context keys for stored memory still use the clock hour, so old data keeps its
meaning.

### E3 and G1 notices

`DriveNoticeMachine` (`ios/RydAR/DriveNotices.swift`) is pure. Rules (all property-tested over 400 random
600-second sequences):

* GPS lost: only after at least one good fix this trip, after 6 s without one, once per outage. A "good" fix is
  one the engine can match on, or a parked phone. Silence between fixes is caught by the 1 Hz tick the drive
  session already runs.
* GPS restored: only after a loss, after 3 s of steady good fixes (gaps over 2.5 s restart the count).
* Coverage: a change must hold 6 s. The outside test uses the existing 1 km margin and re-entry uses the bare
  outline, so a border wobble stays quiet. Cross-border driving into a state with no installed pack is the same
  "outside" case. Notices alternate, starting with leaving.
* Delivery: lost, leaving and entering are spoken with the two warning taps; restored is two taps and the
  screen line, no speech. A notice never changes a warning. If a curve warning plays on the same fix, the notice
  waits one fix. Paused trips say nothing.
* The adult screen shows the line under the status; the teen audio-only screen now says "GPS signal lost.
  Warnings paused." or "Outside road data coverage. Warnings paused." instead of always "Warnings are on."

Limits: restored reuses the two-tap warning haptic (a distinct single tap would need a change to the haptic
engine). Coverage uses the 100 m simplified outlines. Inside an outline there can still be roads with no curve
data, which this does not detect.

### G3 wrong-curve protection (partial)

What the numbers say about the **base** engine (this is the useful finding). A curve whose middle lies straight
ahead of the car looks like "the road ahead" from far away, because beyond 25 m the matcher only compares the
car's course with the bearing to the nearest point. Parallel roads and crossing roads therefore match:

### Synthetic scenarios (150 seeded drives per cell)

| scenario | course noise (deg) | warns, guard off | warns, guard on |
|---|---|---|---|
| own road, curve ahead (should warn) | 0 | 100.0% | 100.0% |
| own road, curve ahead (should warn) | 6 | 100.0% | 100.0% |
| parallel road 20-35 m away (should stay quiet) | 0 | 30.0% | 30.0% |
| parallel road 20-35 m away (should stay quiet) | 6 | 90.7% | 90.7% |
| parallel road 35-60 m away (should stay quiet) | 0 | 0.0% | 0.0% |
| parallel road 35-60 m away (should stay quiet) | 6 | 32.0% | 32.0% |
| crossing road or overpass at 5 deg (should stay quiet) | 0 | 100.0% | 100.0% |
| crossing road or overpass at 5 deg (should stay quiet) | 6 | 100.0% | 100.0% |
| crossing road or overpass at 15 deg (should stay quiet) | 0 | 100.0% | 100.0% |
| crossing road or overpass at 15 deg (should stay quiet) | 6 | 100.0% | 100.0% |
| crossing road or overpass at 25 deg (should stay quiet) | 0 | 100.0% | 100.0% |
| crossing road or overpass at 25 deg (should stay quiet) | 6 | 100.0% | 100.0% |
| crossing road or overpass at 35 deg (should stay quiet) | 0 | 100.0% | 100.0% |
| crossing road or overpass at 35 deg (should stay quiet) | 6 | 99.3% | 99.3% |
| crossing road or overpass at 45 deg (should stay quiet) | 0 | 97.3% | 97.3% |
| crossing road or overpass at 45 deg (should stay quiet) | 6 | 97.3% | 97.3% |
| crossing road or overpass at 55 deg (should stay quiet) | 0 | 52.7% | 52.7% |
| crossing road or overpass at 55 deg (should stay quiet) | 6 | 93.3% | 65.3% |
| crossing road or overpass at 65 deg (should stay quiet) | 0 | 22.0% | 0.0% |
| crossing road or overpass at 65 deg (should stay quiet) | 6 | 91.3% | 0.0% |
| crossing road or overpass at 75 deg (should stay quiet) | 0 | 14.7% | 0.0% |
| crossing road or overpass at 75 deg (should stay quiet) | 6 | 91.3% | 0.0% |
| crossing road or overpass at 85 deg (should stay quiet) | 0 | 100.0% | 0.0% |
| crossing road or overpass at 85 deg (should stay quiet) | 6 | 100.0% | 0.0% |

Read the table as: the percentage is how often a numeric warning played in a drive where it should not (rows
marked "stay quiet"), 150 seeded drives per cell at 14 to 25 m/s with 2.5 m position noise. The "crossing" angle
is the angle between the car's path and the curve's line; 5 degrees is effectively the same road. At 6 degrees
of course noise, a parallel road 20 to 35 m away gets a warning in 91% of drives. 6 degrees is plausible for
GPS course at low speed but is an assumption, not a measurement.

What shipped:

* `CrossingGuard` (`rydar.crossingGuard`, **default off**): beyond 25 m, a curve whose own line differs from
  the car's course by more than 60 degrees is not matched. On the synthetic table it takes crossings of 65
  degrees or more from 91 to 100% false warnings to 0%. On a replay of 233 real Arkansas curves driven both ways
  (466 drives) it lost **zero** true warnings, and warnings spoken fell from 663 to 629. True approaches show a
  tangent error of at most 14 degrees (p99 0), so the 60 degree limit has a wide margin.

| measure | value |
|---|---|
| real Arkansas curves driven | 233 (each both ways, 20 m/s, clean GPS) |
| drives | 466 |
| drives where the true curve warned, guard off | 463 |
| drives where the guard lost the true curve's warning | 0 |
| warnings spoken, guard off | 663 |
| warnings spoken, guard on | 629 |
| fixes where the guard speaks and the base does not (timing and grouping shifts) | 33 |
| drives where the guard warns about a curve the base never warned about | 2 |
| tangent error on true approaches, 30 to 450 m out: p50, p90, p99, max | 0, 0, 0, 14 degrees (10006 fixes) |

* It is off because it can only turn a match down. That is suppression in the sense of the safety rule, even
  though the matcher is part of the base engine and the warnings it removes are for another road. Turning it on
  is a product decision; the numbers above are what that decision needs. Two replay drives did gain a warning
  for a neighbouring curve once a crossing curve stopped holding the lock; I did not hand-inspect them.
* Not solved: parallel roads and opposite carriageways (both are "same direction, offset"), and an overpass or
  underpass on the same heading. With 2D position and heading these are indistinguishable. A smoothed-course
  experiment (average the last three courses when heading and speed agree) raised recall by 0.7 points at
  12 degrees of noise but raised parallel-road false warnings by up to 6.7 points, so it was removed.

Layer and bridge data. Not added, on purpose:

* The RYDC v1 record has no spare bit and the format is declared settled at version 1; a reader built for v1
  would misparse a changed record. The builder also drops every curve that fails `canWarn`.
* `tools/osm/build_state.py` reads only `surface, maxspeed, oneway, junction, ref, area`; `bridge`, `tunnel`,
  `layer` are not read. The Arkansas GIS source's attributes for this were not checked.
* A compatible design for later: an optional trailing section in a pack (curve ids that sit on a bridge or in a
  tunnel, plus a layer number) found through a footer that v1 readers do not read, then a rule "a curve on a
  bridge is matched only if its layer agrees with what the car reports (barometer, or GPS altitude trend)".
  Even then the car's own layer is not known to the app, so this needs a field experiment.

## Tests

| File | Covers |
|---|---|
| `ios/RydARTests/EngineContextTests.swift` (45 tests) | D1, D3, E1, E2 properties; notices machine and engine delivery (E3, G1); sharp-turn caution; teen status line; road-screen drift guard against `canWarn` |
| `ios/RydARTests/MatchAccuracyTests.swift` (5 tests) | G3 measurements, guard safety on real curves, tangent error |
| `ios/RydARTests/SharpTurnReplayTests.swift` (1 test) | D2 on real Arkansas hairpins and ordinary curves |

Run on Linux: `cd tools/osm/swiftcheck && swift test` (set `RYDAR_WS15_REPORT=/path/report.md` to write the
tables). All 142 tests there pass. On macOS CI the same files run in the `RydARTests` target.

Not covered:

* **No UI tests.** The project has no UI test target, and adding one means editing the Xcode project with no way
  to run it here. The view logic that can be tested without a view (status line, notice text, identifiers on the
  rows) is unit tested. The new SwiftUI (vehicle and alert-level rows, wet switch, notice banner) compiles on CI
  but was not looked at on a simulator or device. VoiceOver labels are set (selected trait on chosen rows, hint
  on the wet switch) but not exercised.
* Audio, haptics and the Lock Screen were not tried on a phone. The spoken notices go through the same speech
  call as curve warnings.
* The macOS tests for the existing engine (`TripEngineTests`, `LiveTripTests`) cannot run on Linux because
  they import AVFoundation; they ran on CI.

## Flags added

| Key | Default | Meaning |
|---|---|---|
| `rydar.vehicleProfile` | car | D1 |
| `rydar.alertLevel` | standard | D3 |
| `rydar.roadWet` | false, reset every trip | E1 |
| `rydar.sharpTurnCaution` | on | D2 |
| `rydar.crossingGuard` | off | G3 |

Nothing is uploaded and no permission was added. Vehicle, alert level and wet state stay in `UserDefaults`
on the phone and are not part of the anonymous pass upload.

## Language (after merging WS14)

Every sentence WS15 adds is in `Localizable.xcstrings` with a Spanish value (32 entries): the vehicle and alert-level titles and details, the Wet road switch, the GPS and coverage notices (spoken and on screen), the warning status lines and "Sharp turn ahead. Slow down.". Spoken lines are looked up in the catalog when spoken, so a Spanish device hears Spanish. The grouped counted line is built in `SpokenCopy` in both languages. A unit test (`testEveryEngineContextSentenceHasASpanishCatalogEntry`) fails when a sentence is missing from the catalog. The Spanish was written by an AI and has not been read by a native speaker.
