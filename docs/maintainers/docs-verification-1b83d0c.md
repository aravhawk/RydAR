# Docs verification on a clean checkout: candidate `1b83d0c`

Run 2026-12-22 by the documentation lane. Every command in the README and the contributing guide was run from a fresh `git clone` of `https://github.com/aravhawk/RydAR.git` checked out at the exact SHA, with the real pinned curve file. Nothing was mocked. No Mac, no Xcode and no iPhone were available, so iOS results below come from hosted CI, not from this run.

| | |
|---|---|
| Candidate | `1b83d0cf63dd645717e1061fa607daa0ae253fc9` (draft PR #85, DO NOT MERGE) |
| Also checked | `main` `82205d4f850e1d3dd19788a1727ec90ea05d785d`, and CI-only PR #84 `5b7bd849e0e8f4a565e991c4a6d07b7690c235f5` |
| Host | Amazon Linux 2023, x86_64, 8 CPUs, 30 GB RAM |
| Tools | Python 3.12.13 (venv), Node 24.24.0, pnpm 11.29.1 through Corepack, Swift 6.4.3 |
| Python packages | numpy 2.5.5, pandas 3.1.2, geopandas 1.2.1, shapely 2.2.0, pyproj 3.8.0, pyogrio 0.13.0, scipy 1.18.1, matplotlib 3.11.2, pillow 13.0.0, pytest 9.2.0, requests 2.34.2, markdown-it-py 4.4.0 |
| Curve file | `us_exact.rydu` from release `data-us-exact-v1`, 197,717,693 bytes, SHA-256 `d928ca8ed16a751e18a4a6f7cdfe90dc16f2cc056193f9dc2e87ed0dab2af617` (verified) |

## Results at `1b83d0c`

| Command | Exit | Result |
|---|---:|---|
| `bash tools/ci/fetch_us_rydu.sh` | 1 | `shasum: command not found`. The host has `sha256sum` but not `shasum`. The script then reports a failed size or SHA check. |
| same, with a `shasum` wrapper that calls `sha256sum` first on `PATH` | 0 | `Downloaded and verified ios/RydAR/us.rydu (197717693 bytes)` |
| the manual `curl` + `sha256sum --check` from CONTRIBUTING | 0 | `ios/RydAR/us.rydu: OK` |
| `python -m pip install scipy matplotlib -r tools/requirements.txt` | 0 | |
| `python -m pytest tools/{tests,stats,study,compact,rydu,sources} -q` (the old README command) | 1 | 4 failed, 244 passed, 8 skipped. `tools/stats/test_stats.py::NationalCounts` imports `states` and gets `tools/osm/states.py` when both folders run in one pytest process. |
| `python -m pytest tools/tests tools/study tools/compact tools/rydu tools/sources -q` (what CI runs) | 0 | 238 passed, 8 skipped |
| `python -m unittest discover -s tools/stats` | 0 | 10 tests OK |
| `python -m unittest discover -s ml/tests -t .` | 0 | 54 tests OK, 3 skipped |
| `python tools/ci/check_doc_links.py` | 0 | Relative Markdown links passed |
| `python tools/ci/check_release_privacy.py` | 0 | Privacy manifest, entitlements and capabilities consistent |
| `cd web && pnpm install --frozen-lockfile` | 0 | |
| `pnpm run check` | 0 | `tsc --noEmit` |
| `pnpm lint` | 0 | 0 warnings, 0 errors |
| `pnpm run build` with a global pnpm 12.28.0 first on `PATH` | 1 | pnpm refuses: "This project is configured to use 11.29.1 of pnpm" |
| `pnpm run build` with pnpm 11.29.1 first on `PATH` (`corepack enable --install-directory <dir> pnpm`) | 0 | SEO checks passed. The build rewrites `web/public/sitemap.xml` (`lastmod` dates); do not commit that change unless the pages changed. |
| `pnpm test` | 0 | 127 tests: 126 passed, 1 skipped (Apple root chain test) |
| `cd tools/replay && swift build -c release --scratch-path build/replay` | 0 | about 24 s |
| `replay brief $SHIP ios/RydAR/DemoRoutes/shaffer-rd-two-bends.gpx` | 0 | 5 bends, 4 cues expected; same bends and ranks as at `5b7bd84` |
| `replay recap $SHIP --profile legs ios/RydAR/DemoRoutes/shaffer-rd-two-bends.gpx` | 0 | Priority bends reached 3/3, cued 3/3; forecast held on 5 of 5; 1 off-route cue; identical to `5b7bd84` |
| `RYDAR_CURVES_SQLITE=… swift test --filter BendAheadTests` (in `tools/replay`) | 0 | 15 tests, 0 failures |
| `bash tools/brief/parity.sh --full` | 0 | GPX: IDENTICAL, 121 spoken warnings, sha256 `2c5e892c7a1cebbc`. Synthetic: IDENTICAL, 11,724, sha256 `c267ec685a3328da`. 41 alert-path files unchanged since `a9086bf`. 13 min 56 s. |

`$SHIP` is `--rydu ios/RydAR/us.rydu --arkansas-legacy ios/RydAR/curves.sqlite --arkansas-outline ios/RydAR/ArkansasCounties.json`.

### Edge routes through `replay brief`

Four GPX files written for this check (not committed):

| Route | Output |
|---|---|
| Straight line in Kansas (inside coverage) | `0 bends, 0 cues expected` |
| Mexico City (outside coverage) | `0 bends, 0 cues expected` |
| Gulf of Mexico, offshore (outside coverage) | `0 bends, 0 cues expected` |
| A file that is not XML | `skip …: not a usable route` |

The brief cannot tell "outside coverage" from "no curves here". On the phone both show "No bends with curve data on this route." Recorded as an open issue in [release status](../RELEASE_STATUS.md).

## This docs patch on top of `1b83d0c`

With the docs commit applied on a clean checkout: `check_doc_links.py` 0, `check_release_privacy.py` 0, pytest (CI folders) 238 passed, `tools/stats` OK, `pnpm run check` 0, `pnpm lint` 0, `pnpm run build` 0 (the SEO check reads the new README and accepts its curve count), `pnpm test` 126 passed, 1 skipped. The patch touches only `README.md`, `CONTRIBUTING.md` and `docs/`.

## `main` `82205d4` and PR #84 `5b7bd84`

The same Python and web commands gave the same results on `main` (pytest 4 failed with the README command, 238 passed with the CI command; web 126 passed, 1 skipped). On `main`, `swift test` in `tools/replay` passed 9 tests. On `5b7bd84`, `parity.sh --full`, `brief`, `recap` and the 15 `BendAheadTests` gave the same results as at `1b83d0c`.

## Not run here, and why

| Check | Why | Where the evidence is |
|---|---|---|
| `xcodebuild test` | No macOS or Xcode on this host | Hosted CI [run 51003944157](https://github.com/aravhawk/RydAR/actions/runs/51003944157) at `1b83d0c`: `ios` passed 511 tests, 1 skipped, iPhone 17 Pro simulator, iOS 26.5, Xcode 26.6. The log does not list test names, so which suites ran is taken from the scheme, not the log. |
| `fixtures/brief-demo/record-sim.sh` | Needs macOS and a simulator | Product lane |
| Any physical iPhone check, screenshot or audio check | No device | [Release asset checklist](release-assets-checklist.md) marks these pending |
| The national audit and 10,000-episode simulation | Not re-run, by instruction | [Run 50994029433](https://github.com/aravhawk/RydAR/actions/runs/50994029433); the summary artifact was read to confirm the figures in [release status](../RELEASE_STATUS.md) |
