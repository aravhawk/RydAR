# Contributing to RydAR

Drivers use RydAR on real roads. A change that makes a warning later, quieter or faster than the road allows can hurt someone, so the rules below are strict. Everyone taking part follows the [code of conduct](CODE_OF_CONDUCT.md).

Report vulnerabilities privately as described in [SECURITY.md](SECURITY.md), never in a public issue or pull request.

## Branches and pull requests

- Use a topic branch from `main` and open a focused pull request against `main`. Do not push to `main`.
- Explain the behavior or evidence that changes, and list the commands you ran with their results.
- Only the release owner merges, signs, uploads and submits.
- Add `[skip netlify]` to commit messages that do not change the site. Netlify deploys production only from `main` when `web/`, `README.md` or `netlify.toml` change, and each build uses credits ([Netlify credits](docs/maintainers/netlify-credits.md)).
- Pushes to `ml/bendahead/ci/trigger.json` start a workflow. CI requires that trigger to stay [inert](ml/bendahead/ci/trigger.json); leave it alone.

## Set up

You need git and about 2 GB of disk for the curve file, web dependencies and Swift builds.

```bash
git clone https://github.com/aravhawk/RydAR.git && cd RydAR
bash tools/ci/fetch_us_rydu.sh
```

### The curve file

The app bundles `ios/RydAR/us.rydu` (197.7 MB). It is git-ignored and pinned by size and SHA-256 in `tools/ci/fetch_us_rydu.sh`. Never replace it with a sample, a lossy build or an evaluation artifact. The Arkansas `curves.sqlite` and `curves.rydc` are tracked in git.

The script calls `shasum`, which macOS has. On Linux without it, install your distribution's Perl `Digest::SHA` package (for example `perl-Digest-SHA` on Fedora and Amazon Linux), or fetch and check the file by hand:

```bash
curl -fL --retry 3 -o ios/RydAR/us.rydu \
  https://github.com/aravhawk/RydAR/releases/download/data-us-exact-v1/us_exact.rydu
echo "d928ca8ed16a751e18a4a6f7cdfe90dc16f2cc056193f9dc2e87ed0dab2af617  ios/RydAR/us.rydu" | sha256sum --check
```

## Build and test

- **iOS** (Mac with Xcode, after fetching the curve file): `open ios/RydAR.xcodeproj` and run **Product → Test** on the `RydAR` scheme, or:

  ```bash
  xcodebuild test -project ios/RydAR.xcodeproj -scheme RydAR \
    -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:RydARTests
  ```

  Use any simulator name from `xcrun simctl list devices`. CI uses an iPhone 17 Pro. For device checks, use the [Mac checklist](docs/maintainers/mac-checklist.md).
- **Web** (Node 26, pnpm 11.29.2, for example `npm install -g pnpm@11.29.2`):

  ```bash
  cd web && pnpm install --frozen-lockfile && pnpm run check && pnpm lint && pnpm run build && pnpm test
  ```

  Build before testing: the SEO and launch checks read the `.next` output. The build rewrites the `lastmod` dates in `web/public/sitemap.xml`; do not commit that unless the pages changed. `pnpm dev` serves the pages; `netlify dev` also runs the `/api/*` function.
- **Python** (3.12, in a virtual environment):

  ```bash
  python -m pip install scipy matplotlib -r tools/requirements.txt
  python -m pytest tools/tests tools/study tools/compact tools/rydu tools/sources -q
  python -m unittest discover -s tools/stats
  python -m unittest discover -s ml/tests -t .
  ```

  Keep `tools/stats` out of the pytest run: it and `tools/osm` both have a `states` module, and pytest imports the wrong one.
- **Warning replay** (Linux or macOS, Swift 6): the [replay guide](tools/replay/README.md) compiles the app's own engine files and runs them against the real curve file, including Curve Brief and Trip Recap.
- **Docs:** `python tools/ci/check_doc_links.py` and `python tools/ci/check_release_privacy.py`. If you edit `README.md`, also run `pnpm run build` in `web/`: it fails when the README quotes a curve count that is not in `web/content/curve-totals.json`.

## Safety and data rules

- Nothing may raise a suggested speed, delay a warning, or silence one.
- For changes to storage, data packing or warning behavior, run the identical-warnings replay gate (`bash tools/brief/parity.sh --full`, about 14 minutes) against the same reference inputs before and after. Report differences, including warning timing and ordering; do not accept them by loosening the gate.
- Never commit credentials, private trip data, raw downloads or generated record databases. Keep app and replay fixtures intact.
- Before adding data or models, check the [source catalog](docs/data-sources/STATES.md), [data and licenses](docs/DATA_AND_LICENSES.md) and [model dataset terms](docs/results/datasets.md).

## Writing about RydAR

Docs, release notes and store copy must match [release status](docs/RELEASE_STATUS.md):

- Say what is public (2.0.1) and what is not yet on the App Store (3.x) until it is.
- Quote 10,492,379 as curve records in the dataset, not unique bends. Do not quote 6,810,279 for the app.
- Do not say RydAR makes a road safe, prevents crashes, or is the first or only app with curve warnings.
- Label simulator captures and replays as simulated. Mark physical-device screenshots and measurements pending until someone takes them.
- Do not turn simulator or Linux numbers into battery, field or safety claims.

## Licensing

Project code is licensed under [Apache 2.0](LICENSE). The bundled RSCD-trained weights have [separate terms](ios/RydAR/MODEL_NOTICE.md), and the road data has ODbL and agency terms ([data and licenses](docs/DATA_AND_LICENSES.md)).
