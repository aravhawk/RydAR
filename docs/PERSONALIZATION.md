# On-device adaptive personalization

Status: built behind a flag, **off by default**. Everything runs and stays on the iPhone. Evaluated on simulated drivers only; no real
driver has used it. Measured numbers are in [docs/results/ws12-personalization.md](results/ws12-personalization.md).

## What it does

The base engine warns a driver 12 seconds out (at least 100 m, at most 450 m), lengthened by the existing timing memory (approach
memory, per-curve and per-context braking onset, the onset network) and by camera cautions. Personalization adds one more layer on top of that
result. For one driver it can:

- warn earlier (a longer look-ahead),
- warn more often (a lower threshold for "you are over the suggested speed"),
- lower the suggested speed (Teen mode and camera-seen standing water or snow only).

It can never do the opposite. That is enforced by one pure function and by tests (see Safety).

## Where it sits

```
fix -> TripMatcher.ingest -> score(): base look-ahead (physics + existing memory + camera)
                                      base range (surface, friction, tread, radius)   <- unchanged
                                      personalize(base:profile:context:)               <- new, pure
                          -> warn rules (canWarn, streak, minimum distance, silence, grouping, sound gate) <- unchanged
completed pass -> PassLog.record -> approach_memory, curve_memory, onset_net (existing)
                                 -> driver_profile (new, one row)
```

Code: ios/RydAR/Personalization.swift (pure logic), PassLog.swift (the profile row, the freeze), TripEngine.swift (the call and the flag),
SettingsScreen.swift (toggle and reset).

## What is learned

Each quantity is a RunningEstimate: a running mean for the first five samples, then an exponential average with weight 0.2. Its confidence is
n / (n + 3), so one odd pass moves almost nothing. It extends the existing timing memory instead of replacing it: the same pass record feeds both, and the
profile result is combined with the base by max, so it never double-counts what the memory already added.

| Quantity | How it is measured on a warned pass | Used for |
|---|---|---|
| Reaction lag | seconds from the spoken warning to the first braking: (warning distance - braking-onset distance) / speed, 0 if the driver braked first | extra lead, after a 1 s grace the 12 s base already covers |
| Reaction lag at night / in rain | the same, kept separately when the sun is down (or the clock says night) or the camera sees standing water or snow | blended with the overall lag by n / (n + 3) |
| Entry speed vs suggested | effective approach speed / the unadjusted suggested speed | warn a little below the suggestion (up to 10%) and up to 2 s more lead for habitual overspeed |
| Braking smoothness | peak GPS deceleration while braking for the curve | up to 1.5 s more lead for harsh braking (above 3 m/s2) |
| Teen mode | not learned: a fixed default | +2 s lead and the suggested speed at 95% of the base, from the first trip |

Total extra lead is capped at 6 s, and the look-ahead at 450 m as before.

Passes are recorded against the base range, never the personalized one, so the profile cannot learn from its own adjustments.

**Night.** Dark means the existing clock rule (7 pm to 6 am) or the sun below the horizon, computed on the phone from the time and the
position with the Astronomical Almanac formulas (isDarkNow, accurate to about 0.01 degrees). Either one can only turn "dark" on.

**Rain.** There is no weather call and there are no wipers. The only signal is the existing camera reading (standing water or snow) and only when
the driver has the camera check on. It lowers the suggested speed to 95% and selects the rain lag bucket. With the camera off, rain is not seen.

## Safety

The rule: personalization may only make warnings earlier, more frequent or more conservative. It never raises the suggested speed, never
delays a warning past the base timing, never silences a base warning, and never relaxes Teen mode or the surface, friction, canWarn, clamp,
minimum-warning or silence rules.

Proof sketch, for one decision. The base gives look-ahead L, suggested speeds (lo, hi), warn threshold w, and shouldWarn = effective > w.
personalize returns

- L' = max(L, T), so L' >= L; T <= 450 (the 450 m cap holds unless the base already exceeded it);
- lo' = min(lo, lo * f), hi' = min(hi, hi * f), with f = 0.95^(teen) * 0.95^(wet) <= 1, so neither number can rise;
- w' = min(w, w * f * (1 - c), lo') with 0 <= c <= 0.1, so w' <= w;
- shouldWarn' = shouldWarn OR effective > w'. A warning the base gave stays given.

A warning fires when the curve is inside the look-ahead and the speed is above the threshold. Both conditions are monotone in L (bigger) and w (smaller), so a decision that
warned before still warns, and warns at a distance at least as large. All other gates run on values personalization does not touch: curve
quality and canWarn, the surface and tread friction that make the base range, the minimum warning distance and seconds, the silence set, the
fix streak, junction ambiguity and the sound gate. Teen adds to every term, so Teen is never looser than the same driver outside Teen mode, and Teen mode itself (sound on,
camera off, never logged for study) is not read or changed. Non-finite inputs return the base unchanged.

What the proof does not cover: at the engine level, one warning is spoken per fix and nearby curves can be grouped into one sentence, so an earlier
warning for curve A can regroup curve B. The tests check the engine-level claim empirically (below) rather than proving it.

### Tests

ios/RydARTests/PersonalizationTests.swift. Every loop uses a seeded generator and names its seed and case.

- 50,000 random decisions built from the real lookAheadMeters, screeningRange and effectiveSpeedMPH, asserting every clamp, the Teen ordering and the Teen floor.
- 2,500 random drives through the real TripMatcher, personalization on against off with the same fixes: per-curve first warning never later, never fewer
  warnings, look-ahead never shorter, suggested speed and the spoken number never higher, curves canWarn rejects stay silent in both, the pass log unchanged.
- 800 Teen drives against the same profile outside Teen mode.
- Off means off: with no profile passed, the engine's output is identical to before.
- Storage: nothing is written while the switch is off, the profile survives reopening, reset clears it and keeps trips and the base memory, Reset all data clears it.
- Mutation check: breaking one clamp at a time (lead may shrink, suggested speed may rise, a warning may be silenced) makes the tests fail with tens of thousands of assertion failures.

They run in the app's XCTest target (macOS CI) and on Linux through tools/osm/swiftcheck.

## Study mode: learning is frozen on muted trips

The pilot study (docs/STUDY_PROTOCOL.md) compares warned and muted trips. If muted trips could teach the app, a later warned trip would warn
differently because of what the driver did without warnings, and the arms would no longer be comparable. When a trip's study condition is
muted, TripEngine records the pass row (the study and debrief still need it) and calls PassLog.record(learn: false). That skips the
approach memory, the per-curve memory, the onset network and the personalization profile. This applies whether or not personalization is on, because
the existing timing memory has the same confound. Personalization is applied identically on muted trips (it decides the warning point the study
logs) and only learns on warned trips. A test drives the same fixture as muted and as warned and checks that only the warned one learns.

Remaining confound, stated plainly: with personalization on, the warned arm gets a driver-tuned warning. The study then measures "personalized warnings against none".
Turn personalization off for a study of the standard warning.

## Privacy

- Stored on the phone, in the existing pass-log database: one row, driver_profile, holding five running estimates (a sample count and a value each) and a pass total. No place, time, route, curve id or trip.
- Nothing is uploaded. The profile is not in the anonymous pass upload body, and Contracts/ is unchanged.
- Learning happens only while the switch is on. With it off, the profile is neither read nor written.
- Reset: Settings > Personalization > Reset what RydAR learned (clears the profile; trips and the base timing memory stay). Settings > Reset all data clears it too.
- No new permission, no network call, no weather service. Nothing here uses Kaggle or any outside data.

## The flag

UserDefaults key rydar.personalization. PersonalizationFlag.defaultEnabled is false on this branch. The Settings toggle ("Adapt warnings to my
driving") writes the same key. It is read when a trip begins, so a change applies from the next trip. Tests can force it with
TripEngine.personalizationOverride.

## Limits

- Evaluated on simulated drivers on two Arkansas routes. Simulated drivers are not real drivers. Whether earlier warnings change what a real driver does is not shown.
- A warning needs a confident curve match (heading confidence 0.9 and three fixes), so on a bend that only aligns late, a longer look-ahead gains nothing. That is why the fast-late-braker, whose learned extra lead is 3.4 s, gains only 2.6 m on these routes.
- Reaction lag is measured from 1 Hz GPS fixes and a braking detector that needs a fix to see a slowdown, so it has about one second of resolution. In the simulation the learned lag landed within 0.75 s of the modeled reaction time (typical 1.9 vs 1.5, cautious 0.6 vs 1.0, fast-late-braker 2.4 vs 3.0, harsh-braker 1.9 vs 2.0, teen 2.0 vs 2.5, night-driver 2.8 vs 3.5 in the dark).
- Lag is measured from the warning, not from the curve, so earlier warnings do not make the estimate chase itself (the existing memory measures from the curve and can). The cost is that extra lead only falls as the exponential average forgets, about five passes.
- The profile is one per phone. Several drivers sharing a phone share a profile; Teen mode keeps its floor either way.
- Peak deceleration comes from GPS speed at 1 Hz and is smoothed.

## Reproduce

```
tools/replay/run_ws12.sh          # builds the replay tool, runs the evaluation and the Linux tests, writes docs/results/ws12-personalization.{md,json}
(cd tools/osm/swiftcheck && swift test --filter PersonalizationTests)
```
