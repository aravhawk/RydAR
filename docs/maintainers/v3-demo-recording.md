# v3 demo recording: two bends, airplane mode

A 4 to 5 minute recording of the v3 loop on the bundled Shaffer Rd demo route, with no network for the whole take. The two bends being compared, and the cues to expect, are in [fixtures/brief-demo/README.md](../../fixtures/brief-demo/README.md).

Title card, also shown at the top of Curve Brief:

> See the tight bends before you leave. Hear them coming even when you lose signal.

| | Rig B: simulator (default) | Rig A: iPhone |
|---|---|---|
| Effort | One command, no taps | About 20 manual steps |
| Taps | Done by `BriefDemoRecordingUITests` | By hand |
| Location | Host agent plays `legs.json` leg by leg | Xcode → Simulate Location with `shaffer-rd-drive.gpx` |
| Offline proof | The script refuses to record until the Mac cannot reach apple.com or github.com. The simulator has no airplane mode of its own. | Airplane mode in the status bar |
| Audio | None in the video. The script writes the spoken cues as `.srt` captions, timed from the app's own cue log. | iOS Screen Recording captures app audio |
| Self-check | PASS or FAIL against the expected cues | By ear, against the list below |
| Verified | Control flow dry-run on Linux with stubbed Apple tools. **Not yet run on a Mac.** | **Not yet run.** It depends on Xcode reporting speed for simulated fixes. |

Use Rig B unless you need the airplane icon or the real voice on camera. Then use Rig A, and keep a Rig B take as backup.

## Rig B: simulator, one command

On a Mac with Xcode 26 (the CI uses 26.6) and this branch checked out:

```bash
bash fixtures/brief-demo/record-sim.sh            # the brief take
bash fixtures/brief-demo/record-sim.sh steady     # optional second take, see below
```

The script:

1. checks Xcode and the pinned `us.rydu`, downloading it once if missing (this needs network)
2. picks or creates and boots an iPhone 17 Pro simulator (`RYDAR_DEMO_DEVICE` to change it), then builds the app and the UI tests (`build.log` in the printed take folder)
3. asks you to turn off the Mac's Wi-Fi and unplug Ethernet, then **refuses to continue while apple.com or github.com is reachable**
4. starts the host agent and `simctl io recordVideo`, and runs `BriefDemoRecordingUITests`. The test launches a fresh app (onboarded, tire "Not sure", camera off, Standard alerts, mph, wet off) parked at the route start. It opens Curve Brief → Demo route, holds on Bend A and Bend B, taps **Use this brief for the next trip**, holds on **Brief ready**, and starts a Driver trip. The agent plays the drive leg by leg. Then the test taps Pause → **I'm parked · end trip**, holds on Trip Recap, and taps Continue and Done.
5. stops the recording and compares every spoken cue with the expected list

The test **fails the take** in any of these cases: Bend A does not say "Expect a cue: slow to 20 mph", Bend B does not say "Likely quiet", or the recap does not show Bend A "Cued, as forecast" and Bend B "Quiet, as forecast" (steady take: "Cued, not forecast"). The cue check fails it if any expected advice number is missing or out of order: 24, 23, 20, 13, 28 (steady: 24, 23, 20, 13, 20, 15). An extra cue is listed but does not fail the take, because the simulator delivers more fixes near the route end than the replay does. The first hosted rehearsal (run 51006877311) heard an extra 15 mph cue for `007-6676-7205` that way. `--strict` fails on extra cues as well.

The agent starts each leg only after the app reports a fix within 20 m of the previous leg's end. The test waits for the route end instead of a fixed time. In run 51006877311 the hosted simulator moved the car at about half the requested speed. Timed leg switches then jumped the car about 500 m past Bend A, and the 20 mph cue never had a chance to play. A leg that never arrives is logged as a `leg` event and fails the take.

Each run prints a new output folder under `build/brief-demo/`. Rehearsal and offline takes never overwrite each other. The build cache stays in `build/brief-demo/dd`. Run one take at a time for the shared simulator/cache. Files in the printed take folder:

| File | What |
|---|---|
| `take-brief.mov` | The video, with no audio |
| `take-brief.srt` | The cues as captions. Load it in QuickTime, iMovie or Final Cut, or burn it in with `ffmpeg -i take-brief.mov -vf subtitles=take-brief.srt out.mp4`. Expect up to about 1 s of caption offset. |
| `events/brief-demo-brief.jsonl` | Every cue line and time, from the app's debug log |
| `test.log`, `test-brief.xcresult` | The UI test run, with screenshots at the drive end and the recap |

The last line is `PASS: keep this take.` or `FAIL: do not keep this take.` Turn the Mac's Wi-Fi back on afterwards.

Options: `RYDAR_DEMO_HOLD=5` holds each screen longer (default 3 s). `--rehearse` skips the offline gate for a practice run; never publish a rehearsal take as an airplane-mode demo.

To record the real voice as well, capture the Mac's audio output while the script runs: the simulator speaks through the Mac. For example, use QuickTime → New Audio Recording with a loopback device such as BlackHole as the output. Line the audio up against the captions.

## Rig A: iPhone, exact steps

You need a Mac with Xcode 26, an iPhone on iOS 17 or later with **Developer Mode** on (Settings → Privacy & Security → Developer Mode), a **USB cable** (Wi-Fi debugging drops in airplane mode), and the RydAR signing team. A personal team cannot sign `org.rydar.app` with its App Attest and Live Activity entitlements. Use an iPhone without App Store RydAR trips you want to keep, because the debug build installs over it.

**Prepare (Mac online):**

1. In the repo: `bash tools/ci/fetch_us_rydu.sh`
2. Open `ios/RydAR.xcodeproj`. Select the **RydAR** scheme and your iPhone.
3. Product → Scheme → Edit Scheme → **Run**:
   - Info: Build Configuration **Debug**.
   - Arguments → Arguments Passed On Launch: add `-rydar.uiTest YES`. The debug build then fills in a course and speed accuracy if Xcode's simulated fixes leave them out. This is the same shim the simulator rig uses, and it is absent from Release builds.
   - Options: **Allow Location Simulation** on, Default Location **None**.
4. Run (⌘R) and wait for the app on the phone.
5. On the phone: finish onboarding. Location: **Continue** → **Allow While Using App**, with Precise Location on. Tire: **Not sure**. Camera check: **off**. Help map curves: **Not now**.
6. Settings in the app: alert level **Standard**, **Use metric** off. Back on Home, check that **Wet road** is off if the drive screen shows it.
7. In Xcode: Debug → Simulate Location → **Add GPX File to Project…** → `fixtures/brief-demo/shaffer-rd-start.gpx`. Then Debug → Simulate Location → **shaffer-rd-start**. Home must show an enabled **Start trip**.
8. Add `fixtures/brief-demo/shaffer-rd-drive.gpx` the same way, but do **not** select it yet. Adding the files edits the Xcode project; undo that later (step 21).

**Go offline:**

9. On the phone, in Control Center: **Airplane Mode on**, then **Wi-Fi off**. Check that Xcode still shows the app running over the cable.
10. Turn on Do Not Disturb, turn the volume up, and make sure the silent switch is off.
11. Control Center → long-press Screen Recording: **Microphone off**, then Start Recording.

**Record:**

12. Pull down Control Center for 2 s so the airplane icon is on camera, then close it.
13. Home → **Curve Brief**. Hold on the download line.
14. **Demo route**. Scroll to **Review first**. Hold on #2, "Shaffer Rd at 1.0 mi … Expect a cue: slow to 20 mph."
15. Scroll to **All bends in route order**. Hold on #5, "Shaffer Rd at 1.3 mi … Likely quiet: you should already be under 20 mph", and the 13 mph hairpin above it.
16. **Use this brief for the next trip** → Home shows **Brief ready**. **Start trip** → **Driver** → start.
17. Right away, in Xcode: Debug → Simulate Location → **shaffer-rd-drive**.
18. **Speed check, within 15 seconds:** the drive screen must show a speed near 55 mph. If it shows no speed, "Speed unknown" or "Direction unknown", stop. This Xcode does not deliver usable motion to the engine, so use Rig B. Do not change the app.
19. The drive takes about 170 s. Expect five cues: 24, 23, 20, 13 and 28 mph. Bend B, right after the 13 mph cue, stays quiet. About 10 s after the 28 mph cue, tap **Pause**, then **I'm parked · end trip**.
20. Trip Recap: hold on "Priority bends reached: 3 of 3", "Forecast held on 5 of 5 bends reached", and Bend B **Quiet, as forecast**. Tap **Continue**, then **Done**. Stop the screen recording.

**Clean up:**

21. Xcode: Debug → Simulate Location → **Don't Simulate Location**. In the repo: `git checkout -- ios/RydAR.xcodeproj` to drop the added GPX references. Turn airplane mode off.

Keep the take only if the five cue numbers match. Timing may differ by a few seconds.

## Optional second take: an honest difference

The steady take holds 33 mph through the hairpin. With the same brief, the recap shows Bend B as **Cued, not forecast**, because the driver did not slow the way the brief assumed. On Rig B: `bash fixtures/brief-demo/record-sim.sh steady`. On Rig A it needs a constant-speed GPX, which is not provided; use Rig B. Keep this take: it shows that the recap reports differences instead of hiding them.

## If a take fails

- **A cue is missing that the replay speaks:** stop. File it as a safety issue with the recording, `events/*.jsonl` and `test.log`. Do not edit the expected list.
- **The cue numbers match but a screen assertion failed:** the UI changed. Fix the test or the copy, then re-record.
- **"The Mac can still reach the internet":** some interface is still up, for example Ethernet, a USB tether or a VPN. Turn it off.
- **The build failed:** see `build.log` in the printed take folder. The build runs before the offline gate, so it never needs network after that point.
