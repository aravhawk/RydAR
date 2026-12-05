# Integration merge audit

Audit baseline: `394f02a`. Counts are `git log 394f02a..origin/conrad/<branch>` before any merges. All other remote Conrad branches had zero unique commits at that baseline.

| Branch (under `conrad/`) | Unique commits | Retained in integration | Superseded or intentionally kept separate |
| --- | ---: | --- | --- |
| `integration-cleared-model` | 10 | No merge. Integration has `tools/make_cleared_branch.sh` and the cleared model package with matching blob IDs. | Generated selector/package swap and sync merges; integration has later WS18 notes. Preserve the exact reviewed snapshot with `backup/cleared-model`. |
| `results-doc` | 5 | Latest WS10/11/17/19/21 evidence and 51-row table in `docs/CONRAD_RESULTS.md`, plus integration’s newer WS18 section. | Earlier results-only snapshots and stale flag/run descriptions; current integration reconciles both histories. |
| `authoritative-road-inventories` | 27 | Official inventory comparisons, IA/MO result JSON and the inventory freshness check. | 26 commits shared with build-b; no duplicate import. |
| `ws10-build-b` | 41 | Main state-build pipeline, adapters, conflation, TIGER and Socrata fallback, Arkansas continuity, provenance, pack tools, and tests. | Earlier variants remain historical evidence; integration already had the newer `tools/rydu` tools. |
| `ws10-data-sources` | 9 | State catalog, rows and generator, plus the branch’s latest licensed-build and disposition notes. | First eight commits shared with build-b. |
| `ws10-fanout` | 42 | Final delivery ledger, checksums, and pinned Linux/Kaggle method. | 34 commits shared with build-b; older build configs did not replace the licensed variants. |
| `offline-us-format` | 1 | Final offline packaging and verification in the overview and national results note. | No app changes; existing format and engine remain. |

## Size and app guard

The pre-merge object scan found **no new blobs over 2,000,000 bytes** in any of the seven branches, including their unique history. No record databases, SQLite dumps, archive bundles, OSM extracts, or raw logs entered integration. The 4.6+ GB of record sets remain outside Git; the fan-out ledger identifies deliveries by SHA-256. The merge left iOS, web, replay, and RYDU files byte-for-byte unchanged from the baseline, including PR #33 and the 441-test iOS suite.

## Commit inventory

- `integration-cleared-model`: `2acc353`, `0304b2a`, `e69877f`, `69b616e`, `487f35f`, `4df9303`, `d481d88`, `2f85beb`, `f88127f`, `3204386`.
- `results-doc`: `7144433`, `38f6baa`, `4488ca8`, `25257e8`, `ec68b41`.
- `authoritative-road-inventories`: `8a617da`, `fce205a`, `1fb56fc`, `f1a493d`, `7306dde`, `6087764`, `b19a495`, `26e3751`, `b2072f2`, `36fd7f1`, `5d18b34`, `befe668`, `8c728c0`, `cf98708`, `e78fcab`, `92ffdf6`, `dcd931b`, `16f01aa`, `3f42b4b`, `fbed112`, `ced5bd5`, `ac867e8`, `870b1a7`, `f723123`, `7b0353e`, `8ed39f9`, `46e5a7b`.
- `ws10-build-b`: `f589466`, `3762cdc`, `c6e5910`, `492df6d`, `159e2ce`, `c45b33f`, `d961116`, `32fb877`, `7f7fa59`, `76cb3ce`, `a464639`, `fce205a`, `1fb56fc`, `4497e3a`, `f1a493d`, `336a212`, `ba3c3b9`, `19d4af4`, `7306dde`, `6087764`, `b19a495`, `26e3751`, `b2072f2`, `36fd7f1`, `5d18b34`, `befe668`, `8c728c0`, `cf98708`, `e78fcab`, `92ffdf6`, `dcd931b`, `16f01aa`, `3f42b4b`, `fbed112`, `ced5bd5`, `ac867e8`, `870b1a7`, `f723123`, `7b0353e`, `8ed39f9`, `46e5a7b`.
- `ws10-data-sources`: `1459826`, `92ffdf6`, `dcd931b`, `fbed112`, `ac867e8`, `870b1a7`, `f723123`, `8ed39f9`, `46e5a7b`.
- `ws10-fanout`: `a569928`, `492a2ff`, `daed9ca`, `ad32f59`, `c734ebb`, `8b041bc`, `6c91524`, `7918436`, `32fb877`, `7f7fa59`, `76cb3ce`, `a464639`, `fce205a`, `1fb56fc`, `4497e3a`, `f1a493d`, `336a212`, `ba3c3b9`, `19d4af4`, `7306dde`, `6087764`, `b19a495`, `26e3751`, `b2072f2`, `36fd7f1`, `5d18b34`, `befe668`, `8c728c0`, `cf98708`, `e78fcab`, `92ffdf6`, `dcd931b`, `16f01aa`, `3f42b4b`, `fbed112`, `ced5bd5`, `ac867e8`, `870b1a7`, `f723123`, `7b0353e`, `8ed39f9`, `46e5a7b`.
- `offline-us-format`: `4ea3129`.
