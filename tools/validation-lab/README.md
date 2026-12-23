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

## Headless batch replay (`batch.py`)

`batch.py` runs the same native harness binaries headless, at scale, with no graphics. The design is
**10,000 distinct geometries × 2 directions × 5 speeds × 10 GPS regimes = 1,000,000 paired episodes**, cut into
disjoint shards of whole geometries (default 1,000 episodes). Episode `o` and its noise seed are fixed by
`sha256(seed | o)`, so any shard can be rebuilt alone, by any worker, in any order.

```bash
B=../.lab-work/batch-build      # build_arm.sh ref/cand into $B first (see above)
python3 tools/validation-lab/batch.py plan RUN --ref $B/build-ref/release/lab-harness --cand $B/build-cand/release/lab-harness
python3 tools/validation-lab/batch.py run RUN --workers 8 [--limit-shards K]   # resumable: rerun the same command
python3 tools/validation-lab/batch.py verify RUN                               # exit 0 only when complete and clean
python3 tools/validation-lab/batch.py report RUN --out aggregate.json          # counts only, no coordinates or record IDs
python3 tools/validation-lab/batch.py capacity inventory.jsonl --floor 50      # exit 1 if any stratum is under the floor
LAB_BATCH_BIN_DIR=$B python3 -m unittest discover -s tools/validation-lab/tests
```

- **Frozen plan.** `plan` writes `RUN/config.json` once, with its sha256, the two binaries' sha256 and source
  commits, the store files' sha256, the geometry-set hash and the Swift version. `run` refuses to start if any of
  them changed, and a plan is never rewritten.
- **Native engine.** One harness process per arm per shard opens the curve store once, read-only, and gives every
  episode a fresh `TripEngine` and `PassLog`. Nothing is re-implemented in Python.
- **Sealing.** A shard is sealed only when both arms returned exactly the expected episodes: missing, extra,
  duplicate and malformed records are counted and block the seal. Records are compared canonically, sorted by
  ordinal. The receipt carries its own sha256 and is written atomically (temp file, fsync, rename).
- **Resume.** Sealed shards are skipped. Unsealed, failed or half-written shards are rebuilt from scratch.
  A receipt that fails its hash, or names another config, stops the run (`--quarantine-corrupt` sets it aside
  and recomputes).
- **Public output.** `report` streams the receipts. It gives planned vs completed volume, shard states, integrity
  counts, parity, descriptive cue counts from the reference arm and throughput, plus bottom-K sampled traces in
  relative metres. Traces are sampled only from synthetic geometry; a `curves-sqlite` run never stores or
  publishes a trace.
- **Not measured.** Warning accuracy: these episodes have no independent labels. Parity (reference vs candidate)
  is the only check.
- **Geometry sources.** `synthetic` (default) invents bends at made-up ocean points. `curves-sqlite` takes curve
  rows named in a private candidates file and the pinned store files. Use it only outside the repo, and never
  commit its run directory.
- **Capacity.** `capacity` reads `{"stratum", "key", "eligible", "prior"}` lines. It tops each stratum up to the
  floor with eligible extras in `sha256(seed | key)` order and fails closed if a stratum still falls short.
  The floor is never lowered.

Measured 2026-12-23 in the sandbox (8 CPUs, Swift 6.4.3, synthetic store with 10,000 curves). One 1,000-episode
shard on 1 worker took 11.0 s for both arms. 8 shards on 8 workers took 25–27 s, about 600 engine episodes/s.
Each harness process peaked at about 36 MB. The 1,000,000-episode plan has **17 of 1,000 shards completed**
(17,000 episodes); the rest is capacity, not a result. The synthetic store is far lighter than the national
store, so these rates do not predict a national run.
