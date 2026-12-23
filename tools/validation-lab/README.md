# Validation Lab: synthetic website demo

`/validation-lab` on the site replays **invented roads** through two pinned builds of the real RydAR warning engine.
No map, road database, GPX file or real location is used for the replays.

| Piece | What it is |
|---|---|
| `harness/main.swift` | Reads fixes (JSON lines) and writes what the engine said at every fix. It is compiled together with the engine files that a source tree's `tools/replay` links from `ios/RydAR`; it adds nothing to the logic under test. |
| `build_arm.sh` | Builds that harness from one clean source tree in a scratch SwiftPM package. Nothing under `ios/` is changed. |
| `synth_demo.py` | Makes three quarter-circle bends (70, 120, 180 ft) and a straight road by math, at made-up spots in open ocean; writes a new scratch SQLite curve table holding only `SYN-*` rows; drives five profiles (clean, GPS noise, drifting GPS with heading jitter, dropouts, other direction); runs both builds twice with `--store sqlite`; refuses to write unless all four outputs are byte-identical; exports `web/public/lab/demo-v1.json` with relative metres, anonymous slugs and cue text only. |

```bash
W=../.lab-work
git worktree add --detach $W/ref a9086bf556146c132175d6be822bd8a03828044c      # 2.0.1 build 9
git worktree add --detach $W/cand 298a5075c07bbf8537f087c65cc6a74dc869bfe5     # 3.0 candidate (rydar/v3-speech-wip)
bash tools/validation-lab/build_arm.sh ref $W/ref $W && bash tools/validation-lab/build_arm.sh cand $W/cand $W
python3 tools/validation-lab/synth_demo.py --ref $W/build-ref/release/lab-harness --cand $W/build-cand/release/lab-harness
python3 tools/validation-lab/synth_demo.py --check --ref ... --cand ...       # rerun and compare with the committed file
python3 -m unittest discover -s tools/validation-lab/tests
```

The page's study table (`web/content/lab-summary.json`) holds aggregate counts only from the separate 10,000-episode
study on Arkansas GIS Office curves (branch `lab/validation-lab`, run `full-seed1`). No trace, geometry or curve ID from
that study is in this tree or on the site.

Verified 2026-12-23 on Linux x86_64, Swift 6.4.3: harness binaries sha256 `34ba3008…7a7` (ref) and `7ef9a815…9bf`
(cand); all four demo runs produced engine output sha256 `f98101e3…d920`. Every bend got one cue (about 6.5 to 13.5 s
before entry); both straight drives stayed silent.
