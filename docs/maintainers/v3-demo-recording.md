# v3 demo recording: two bends, airplane mode

A 4 to 5 minute screen recording of the v3 loop on the bundled Shaffer Rd demo route. The phone is in airplane mode for the whole take. The two bends being compared, and the expected cues, are in [fixtures/brief-demo/README.md](../../fixtures/brief-demo/README.md).

Download line, shown at the top of Curve Brief and used as the title card:

> See the tight bends before you leave. Hear them coming even when you lose signal.

## Choose a rig

| Rig | Audio in the recording | Location | Use when |
|---|---|---|---|
| **A. iPhone, wired to a Mac** (preferred) | Yes. Use iOS Screen Recording. | Xcode → Debug → Simulate Location → `fixtures/brief-demo/shaffer-rd-drive.gpx` | You want proof on the shipping hardware |
| **B. Simulator** | No. `simctl io recordVideo` has no audio. Capture the Mac's audio separately (QuickTime with a loopback device). | `bash fixtures/run-brief-demo.sh` | No device is free |

Rig A depends on one thing not yet checked on a device: Xcode GPX playback must report a valid speed and course. The engine treats a fix with speed or course below zero as "direction unknown" and does not warn on it. If the drive screen shows "Direction unknown" or no speed, switch to Rig B. Do not change the engine.

## Before recording

1. Install a Debug build from this branch (see the README, "v3 product loop"). Finish onboarding: Driver, tire answer "Not sure", camera check **off** (the simulator has no camera, and a camera-lowered surface would change the advice), Help map curves → Not now.
2. Settings: alert level **Standard**, units **mph**, wet road off. The demo numbers assume these.
3. Rig B only: launch with the test shim, which fills in the course the simulator leaves out:
   `xcrun simctl launch booted org.rydar.app -rydar.uiTest YES`
4. Park the location at the route start: `xcrun simctl location booted set 36.40933,-93.92098` (Rig B), or start the Xcode simulation and pause it right away (Rig A).
5. **Airplane mode on**, Wi-Fi off. On the simulator, also turn off the Mac's Wi-Fi so the take is honest.
6. Volume up, silent switch off, Do Not Disturb on.

## Shot list

| # | Time | On screen | Say or caption |
|---|---|---|---|
| 1 | 0:00 | Open Control Center: airplane mode on, Wi-Fi off. Close it. | "Airplane mode. No signal." |
| 2 | 0:05 | Home → **Curve Brief**. Hold on the download line. | Title card: the download line |
| 3 | 0:12 | Tap **Demo route**. The brief appears. Leave cruise speed at 55 mph. | "Five bends, ranked by BendAhead, from the map on the phone." |
| 4 | 0:20 | Scroll to **Review first**. Show #2, "Shaffer Rd at 1.0 mi", 20 mph: "After 0.8 mi of open road you could arrive near 55 mph. Expect a cue: slow to 20 mph." | "Bend A: 222 ft, 20 mph, after a long straight." |
| 5 | 0:35 | Scroll to **All bends in route order**. Show #5, "Shaffer Rd at 1.3 mi", 20 mph: "Likely quiet: you should already be under 20 mph." Then the row above it, the 13 mph hairpin. | "Bend B: the same 221 ft, the same 20 mph. It comes 70 ft after a 13 mph hairpin, so you are already slow. Same sharpness, different forecast." |
| 6 | 0:55 | **Where pace may change**: the 55 → 20 and 55 → 13 rows. | "Where the pace changes." |
| 7 | 1:00 | Optional: **Read brief aloud** for a few seconds, then **Stop reading**. | |
| 8 | 1:10 | **Use this brief for the next trip** → Home shows **Brief ready** with the three priority bends. | "Briefed before we leave." |
| 9 | 1:20 | **Start trip** → Driver → start. Start the location playback (Rig A: resume the Xcode simulation; Rig B: `bash fixtures/run-brief-demo.sh`). | "Same v2 voice alerts. Nothing new while driving." |
| 10 | 1:25–4:15 | The drive screen. Hear five cues: 24, 23, 20, 13, 28 mph. Point out that Bend B, right after the 13 mph cue, stays quiet. | Caption each cue's mph as it plays. |
| 11 | 4:15 | **End trip** → **Trip Recap**. | |
| 12 | 4:20 | Show "Priority bends reached: 3 of 3", "Priority bends cued: 3 of 3", "Forecast held on 5 of 5 bends reached", and Bend B "Quiet, as forecast". Show the "Cues for bends off the briefed route: 1" line. | "Forecast against what was actually cued. The off-route cue is shown too." |
| 13 | 4:35 | **Continue** → the v2 Review. **Done**. | End card |

## Optional second take: an honest difference

Run the steady take (`bash fixtures/run-brief-demo.sh steady`, a constant 33 mph) with the same brief. The recap should show Bend B as **Cued, not forecast**, because the driver did not slow for the hairpin the way the brief assumed. Keep this take. It shows that the recap reports differences instead of hiding them.

## Checks after recording

- Count the cues you heard against the expected list in [fixtures/brief-demo/README.md](../../fixtures/brief-demo/README.md). Advice numbers must match; timing may differ by a few seconds.
- If a cue the replay speaks is missing on the phone, stop and file it as a safety issue with the recording. Do not edit the expected list to match.
- Airplane mode must be visible in the status bar for the whole recording.
