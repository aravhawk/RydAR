# Curve Brief two-bend demo

Simulator and device input for the v3 demo. The route is `ios/RydAR/DemoRoutes/shaffer-rd-two-bends.gpx`, built by `tools/brief/make_demo_gpx.py` from the stored vertices of seven bundled Shaffer Rd curves (Benton County, AR) with straight connectors, a 300 m run-up and a 200 m run-out. It is not a surveyed centerline or a recommended route. It sits inside the Arkansas outline, so the app reads it from the bundled `curves.sqlite`, the same device-tested path as v2.

| File | What it is |
|---|---|
| `legs.json` | The drive cut into constant-speed legs that follow the brief's driver (55 mph cruise, 2.5 m/s² braking to each bend's advice, 1 m/s² back up). Built by `tools/brief/make_demo_drive.py`. |
| `shaffer-rd-drive.gpx` | The same drive, one timestamped point per second, for Xcode → Debug → Simulate Location. |
| `shaffer-rd-start.gpx` | One point at the route start, to park a device while the brief is read. |
| `record-sim.sh` | The one-command simulator recording: build, offline gate, recording, `BriefDemoRecordingUITests`, and the cue check. See [the recording guide](../../docs/maintainers/v3-demo-recording.md). |
| `../run-brief-demo.sh` | Manual playback only: plays `legs.json` leg by leg with `simctl location start` (the "brief" take), or the route at a steady 15 m/s (the "steady" take). |

## The two bends

Both are paved with the same radius, so the v2 engine gives both the same advice, 20 mph.

| | Bend A `007-6676-7198` | Bend B `007-6676-7200` |
|---|---|---|
| Radius | 222 ft | 221 ft |
| What comes before | 0.8 mi with no warnable bend | the 92 ft (13 mph) hairpin `007-6676-7199`, 70 ft earlier |
| Forecast arrival | about 55 mph | about 19 mph |
| BendAhead rank | #2, review first | #5, not a priority |
| Forecast cue | Expect a cue: slow to 20 mph | Likely quiet: you should already be under 20 mph |

## Expected results from the Linux replay

Each take below was replayed through the real `TripEngine`. `tools/brief/check_demo_events.py` holds the same advice lists and checks a recorded take against them.

**Brief take** (`replay recap --profile legs`): 5 cues, forecast held on 5 of 5 reached bends, no misses. Bend B stays quiet, as forecast.

1. "Slow to 24 mph for the curve ahead." (`007-6676-7196`)
2. "Slow to 23 mph for the curve ahead." (`007-128-376`, Indian Creek Dr. The engine cues this side-road bend 21 m off the synthetic connector. The recap reports it as an off-route cue.)
3. "Slow to 20 mph for the curve ahead." (Bend A)
4. "Slow to 13 mph for the curve ahead." (the hairpin)
5. "Slow to 28 mph for the curve ahead." (`007-6676-7207`)

**Steady take** (`replay recap --profile constant --speed 15`): a driver who holds 33 mph through the hairpin. Forecast held on 4 of 5 bends. Bend B is "Cued, not forecast" because the driver did not slow the way the brief assumed. Lines 1 to 4 are as above, then "Curves ahead for the next half mile, keep it under 20 mph." (Bend B and `007-6676-7207`) and "Slow to 15 mph for the curve ahead." (`007-6676-7205`, past the briefed stretch).

The simulator delivers fixes on its own clock, so its fix indexes and distance phrases can differ from the replay. Compare the advice numbers and which bends were cued. A cue that is missing on a phone is a safety issue: report it, do not adjust the expectation.
