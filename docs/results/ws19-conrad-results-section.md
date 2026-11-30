## WS19: real-Mac verification (PR: conrad/ws19-mac-verify)

Measured on an M1 Pro MacBook with Xcode 27.2 and iOS 27.2 simulators; details, commands and raw outputs in `docs/results/ws19-mac.md`, `ws19-mac.json` and `ws19-raw/`. Simulator numbers are Mac-process numbers, not iPhone numbers.

| What | Result |
|---|---|
| Unit suite, Xcode 27.2 | 422 of 422 pass on iPhone 17 (70.9 s) and iPhone 18 Pro Max (65.9 s), iOS 27.2; CI on Xcode 26.6 / iOS 26.5 also 422 of 422 (152.4 s) |
| Compiler warnings | 2, both older than this work (`CurveHaptic.swift:96`, `SpeechPrompt.swift:35`); same in Release |
| Core ML, bundled RoadSurface, per frame | ANE 0.57 ms, default 0.86 ms, CPU 1.70 ms, GPU 3.06 ms (p50); first load 0.39 s, later loads 18 ms; on the ANE 79% of the plan cost, only the six input/output edge ops (mul, add, 4 cast) on CPU |
| Core ML parity vs fp32 torch evaluation | max probability difference 0.006 on ANE and GPU, 0.018 CPU-only; no argmax flips |
| WS17 architecture, random weights (conv_small, conv_medium, hybrid_medium) | all ops on the ANE; ANE p50 0.43 / 0.85 / 1.01 ms; parity to PyTorch within 0.005 (ANE) |
| Finding: shipped package normalization | all channels scaled by 1/(255 x 0.229) against training's per-channel std; old converter up to 0.033 probability off PyTorch with one argmax flip, WS17's converter 0.005 or less; reconvert with `ml/ws17/convert.py` |
| Unsigned Release archive | 104.55 MB, 42.80 MB zipped; `curves.sqlite` 92.47 MB; no `us.rydu` in the bundle (about 130 MB more); real thinning size needs your signed export |
| Simulator memory and CPU (Debug app, 10-minute drive, 578 fixes) | CPU mean 21% of one core; memory 54 MB then 88 to 90 MB from minute 3 to the end (flat) |
| Real-simulator drives (WS18's harness) | Old Wire Rd passes as Driver (spoken line), Teen and Passenger; DC and RI routes pass; Haden Rd, the Oklahoma pack and the old-wire distance tolerance fail on live playback (causes in the results file) |
| MPS smoke test | `ml/train_multi.py` crashed on macOS (spawn pickling), fixed; 5 epochs in 129 to 168 s on MPS against 409 to 441 s on the CPU smoke run |
| Labeling tool | passes in Chromium and WebKit 26.0 with screenshots |
| What still needs you | `docs/MAC_CHECKLIST.md`: a real phone drive, signing, upload, thinning size, TestFlight, Siri and calls |
