# Contributing to RydAR

Drivers use RydAR on real roads. A change that makes a warning later, quieter or faster than the road allows can hurt someone, so the rules below are strict.

## Branches and pull requests

Use a topic branch from `main` and open a focused pull request against `main`. Explain the behavior or evidence that changes, and list the commands you ran with their results. Do not push to `main`. Only the release owner merges, signs, uploads and submits.

Draft PRs marked DO NOT MERGE (currently #84 and #85) are candidates for CI and review. Do not merge them, and do not base new work on them unless the product lane asks you to.

**Do not push `ml/bendahead/ci/trigger.json` with a real stage.** A push that changes it on any branch except `main` starts the BendAhead AV2 workflow, and an `eval` stage re-opens the sealed test cities. Work branches carry `{"stage": "none"}`, which starts no job. Never set it to `extract`, `train` or `eval` without the owner's approval.

Add `[skip netlify]` to commit messages that do not change the site. Netlify deploys production only from `main` when `web/`, `README.md` or `netlify.toml` change, and each build uses credits ([Netlify credits](docs/maintainers/netlify-credits.md)).

## Set up

You need git and about 2 GB of disk once the curve file, web dependencies and Swift builds are in place (1.6 GB measured). Clone over HTTPS:

```bash
git clone https://github.com/aravhawk/RydAR.git && cd RydAR
```

### The curve file

The app bundles `ios/RydAR/us.rydu` (197.7 MB). It is git-ignored and pinned by size and SHA-256 in `tools/ci/fetch_us_rydu.sh`:

```bash
bash tools/ci/fetch_us_rydu.sh
```

The script calls `shasum`, which macOS has. On Linux without it, install your distribution's Perl `Digest::SHA` package (for example `perl-Digest-SHA` on Fedora and Amazon Linux), or fetch and check the file by hand:

```bash
curl -fL --retry 3 -o ios/RydAR/us.rydu \
  https://github.com/aravhawk/RydAR/releases/download/data-us-exact-v1/us_exact.rydu
echo "d928ca8ed16a751e18a4a6f7cdfe90dc16f2cc056193f9dc2e87ed0dab2af617  ios/RydAR/us.rydu" | sha256sum --check
```

Never replace it with a sample, a lossy build or the evaluation artifact. The Arkansas `curves.sqlite` and `curves.rydc` are tracked in git.

## Build and test

- **iOS:** On a Mac with Xcode, fetch the curve file, open `ios/RydAR.xcodeproj`, select the `RydAR` scheme and an iPhone simulator, and run **Product → Test**, or run `xcodebuild test -project ios/RydAR.xcodeproj -scheme RydAR -destination 'platform=iOS Simulator,name=<a simulator from xcrun simctl list devices>'`. Use the [Mac checklist](docs/maintainers/mac-checklist.md) for device checks.
- **Web:** Use Node 26 and pnpm 11.29.1 from the `web/` workspace. pnpm 12 refuses to run the build scripts, so put 11.29.1 first on `PATH` (`corepack enable pnpm`). Build before testing because the SEO and launch checks read the `.next` output. Run `cd web && pnpm install --frozen-lockfile && pnpm run check && pnpm lint && pnpm run build && pnpm test`. The build rewrites the `lastmod` dates in `web/public/sitemap.xml`; do not commit that unless the pages changed. Netlify uses its managed OpenNext runtime and the existing Hono function for `/api/*`; use `pnpm dev` for pages or `netlify dev` for the function too.
- **Python:** Use Python 3.12 in a virtual environment. Install with `python -m pip install scipy matplotlib -r tools/requirements.txt`. Run `python -m pytest tools/tests tools/study tools/compact tools/rydu tools/sources -q`, then `python -m unittest discover -s tools/stats` and `python -m unittest discover -s ml/tests -t .`. Keep `tools/stats` out of the pytest run: it and `tools/osm` both have a `states` module, and pytest imports the wrong one.
- **Swift replay (Linux or macOS, Swift 6):** See the [replay guide](tools/replay/README.md). It compiles the app's own engine files and runs them against the real curve file.
- **Docs:** Run `python tools/ci/check_doc_links.py` and `python tools/ci/check_release_privacy.py`. If you edit `README.md`, also run `pnpm run build` in `web/`: it fails when the README quotes a curve count that is not in `web/content/curve-totals.json`.

The last clean-checkout run of all of these, with exit codes, is in [docs verification](docs/maintainers/docs-verification-1b83d0c.md).

## Safety and data rules

Nothing may raise a suggested speed, delay a warning, or silence one. Run the identical-warnings replay gate (for v3, `bash tools/brief/parity.sh --full`) against the same reference inputs before and after changes to storage, data packing, or warning behavior. Report differences, including warning timing and ordering; do not accept them by loosening the gate.

Never commit credentials, private trip data, raw downloads, or generated record databases. Keep app and replay fixtures intact. Check the [source catalog](docs/data-sources/STATES.md), [data and licenses](docs/DATA_AND_LICENSES.md) and the [model dataset terms](docs/results/datasets.md) before adding data or models.

## Writing about RydAR

Docs, release notes and store copy must match [release status](docs/RELEASE_STATUS.md):

- Say what is public (2.0.1) and what is a candidate (3.0) until 3.0 is live.
- Quote 10,492,379 as curve records in the dataset, not unique bends. Do not quote 6,810,279 for the app.
- Do not say RydAR makes a road safe, prevents crashes, or is the first or only app with curve warnings.
- Label simulator captures and replays as simulated. Mark physical-device screenshots and measurements pending until someone takes them.
- Do not turn simulator or Linux numbers into battery, field or safety claims.

Report sensitive security issues privately via [SECURITY.md](SECURITY.md).

Project code is licensed under [MIT](LICENSE). The bundled RSCD-trained weights have [separate terms](ios/RydAR/MODEL_NOTICE.md), and the road data has ODbL and agency terms ([data and licenses](docs/DATA_AND_LICENSES.md)).
