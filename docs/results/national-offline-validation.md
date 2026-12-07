# WS11: exact-radius RYDU from licensed conflated records

The national file contains 49 states and DC. Arkansas continues to use the unchanged bundled store; no union overlay or ID migration is enabled. Source licensing decisions and the per-state counts and retained road-length percentages are recorded in the WS10 build-b reports. The state inventory contains 51 jurisdictions when Arkansas is counted separately.

| Build | RYDU bytes | Warnable curves | Bytes per curve | Decode differences |
|---|---:|---:|---:|---:|
| Licensed app candidate | 197,717,693 | 10,339,070 | 19.12 | 0 |
| Evaluation only | 199,203,346 | 10,440,668 | 19.08 | 0 |
| 46-input licensed dry run | 185,220,360 | 9,700,590 | 19.09 | 0 |

The licensed file's SHA-256 is `d928ca8ed16a751e18a4a6f7cdfe90dc16f2cc056193f9dc2e87ed0dab2af617`. The conflated SQLite reference is 6,041,026,560 bytes, 30.55× the RYDU size. Using the earlier 142-bit/curve model, the modeled floor is 183,518,493 bytes; the file is 14.20 MB (7.74%) above it. This is an extrapolation of the earlier model, not a new information-theoretic bound. The evaluation file includes unlicensed-source inputs and is not for distribution; its Idaho input lacks TIGER, whereas the licensed Idaho input includes it.

## Warning replay

| Run | Drives | SQLite warnings | RYDU warnings | Differing drives | Wall time |
|---|---:|---:|---:|---:|---:|
| Original GPX fixtures, unchanged Arkansas store on both sides | 10 | 20 | 20 | 0 | 0.78 s |
| Seed 1 synthetic, four speeds | 24,000 | 42,141 | 42,141 | 0 | 1,383.07 s |
| Seed 2 synthetic, 3 m jitter | 12,000 | 21,693 | 21,693 | 0 | 694.26 s |

The focus curve, advisory notice and ordered completed passes also matched on every drive. Replay was serial on Linux x86-64. The incremental final pack plus decoder verification took 93.34 s (46 exports reused from the dry run); SQLite reference generation took 195.19 s. The evaluation pack took 262.9 s from a fresh export. These times exclude state-source ingestion.

All nine geographic windows passed the field sweep with zero mismatches, zero radius-bit differences, and zero bounding-box delta. The map-only marker displacement was at most 1.012 m. On integration, [CI run 46440897173](https://github.com/aravhawk/RydAR/actions/runs/46440897173) passed 439 iOS tests including all 12 RydUStore cases.

The dry run missed a Washington warning at fix 51 while approaching `53025-11-171779` at 8 m/s. The lost warning targeted `53025-11-172230` at 13 mph. An isolated replay with the original sample order and seed reproduced it. At the first divergent fix the candidate sets were identical, but their ordering differed: the RYDU reader returned spatial block order, whereas SQLite used its bounding-box index. This changed the engine’s focus/lock sequence. The RYDU near lookup now sorts by the SQLite bounding-box fields with a numeric ID tie-break. That restored the original warning at the same fix; no engine threshold, radius, or encoded geometry changed.
