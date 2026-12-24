# Rehearsal 51015213164: landmark pass, not exact cue parity

Hosted run 51015213164 is a scripted simulator rehearsal, online, on head `bf54c8e`. It is not an airplane-mode, device or parity test.

**App tree.** `bf54c8e` is a merge of the frozen candidate `a152319` plus one added file, `.github/workflows/v3-recorder-check.yml`. `git diff --name-status a152319 bf54c8e` lists only that file. The `ios`, `fixtures`, `tools`, `web`, `ml` and `docs` trees are identical, so the app under test was `a152319`'s.

**What PASS meant.** `tools/brief/check_demo_events.py` (in `5798ba5`) passes when the expected advice list appears in order, as a subsequence. It does not check exact equality with that list. That is a required-landmark check:

| Take | Heard (app) | Replay-derived list | Landmark check | Exact equality with list |
|---|---|---|---|---|
| brief `0sk6ot` | 24, 23, 20, 13, 28, 15 | 24, 23, 20, 13, 28 | pass | **no** (extra 15) |
| brief `3wn4Gq` | 24, 23, 20, 13, 28, 15 | 24, 23, 20, 13, 28 | pass | **no** (extra 15) |
| steady `koSOQc` | 24, 23, 20, 13, 20, 28, 15 | 24, 23, 20, 13, 20, 15 | pass | **no** (extra 28) |

The replay-derived lists came from the replay's own synthetic fixes, not from the fixes the simulator delivered. They are not a v2 baseline for these takes.

**Reconciliation against v2 on the same trace.** Each take's fixes, as the app logged them, were replayed through the pinned v2 engine (`a9086bf`) and through `a152319`. The inputs were `"type": "fix"` events, saved from the run log: 322, 326 and 305 unique fixes with no conflicting duplicates. The comparator was the existing replay `trace --capture`, with one scratch change: per-fix speed taken from the logged `mph`. That change was made in an uncommitted harness copy, and the engine was not modified.

| Take | v2 `a9086bf` lines | `a152319` lines | App lines | v2 vs candidate output |
|---|---|---|---|---|
| brief `0sk6ot` | 24, 23, 20, 13, 28, **15** | same | same | byte-identical |
| brief `3wn4Gq` | 24, 23, 20, 13, 28, **15** | same | same | byte-identical |
| steady `koSOQc` | 24, 23, 20, 13, group 20, **28**, 15 | same | same | byte-identical |

Wording, order and curve IDs match the app (15 = `007-6676-7205`, 28 = `007-6676-7207`). Fix indexes differ by 1 in most cues, and by 6 to 9 for some cues in two takes, because the capture loader resamples by its own index. Treat fix-index lead as unreconciled.

**Conclusion.** The extra cues are baseline v2 behavior on these traces, not v3 regressions. They are not harness-injected cues either. They appear because the hosted simulator's fix stream is denser and slower than the replay's resampled one, so the expected list was incomplete for these traces.

**Gate.** The landmark check is not cue parity. Release parity remains `tools/brief/parity.sh --full`, byte-identical against `a9086bf`. For a recorded take, the parity statement is "app lines equal the v2 engine's lines on the same captured trace", produced as above. Use `check_demo_events.py --strict` only for exact equality with a hand-written list.
