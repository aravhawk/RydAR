# Contributing to RydAR

Use a topic branch from `conrad/integration` and open a focused pull request against it. Explain the behavior or evidence that changes, and list the commands and results you verified. Do not push to `main`.

## Build and test

- **iOS:** On a Mac, open `ios/RydAR.xcodeproj`, select the `RydAR` scheme and an available iPhone simulator, and run **Product → Test**. Use the [Mac checklist](docs/maintainers/mac-checklist.md) for device checks.
- **Web:** Use Node 24 and pnpm 11.29.1 from the `web/` workspace. The App Router prerenders the pages into `.next`. Build before testing because the SEO and launch checks read that output. Netlify uses its managed OpenNext runtime and the existing Hono function for `/api/*`. Use `pnpm dev` for pages or `netlify dev` for the function too. Run `cd web && pnpm install --frozen-lockfile && pnpm run check && pnpm lint && pnpm run build && pnpm test`.
- **Python:** Use Python 3.12 in a virtual environment. Install with `python -m pip install scipy matplotlib -r tools/requirements.txt`. Run `python -m pytest tools/{tests,stats,study,compact,rydu,sources} -q` and `python -m unittest discover -s ml/tests -t .`.
- **Replay and docs:** See the [Swift replay guide](tools/replay/README.md) for fixture paths and commands. Run `python tools/ci/check_doc_links.py` after moving or linking documentation.

## Safety and data rules

Nothing may raise a suggested speed, delay a warning, or silence one. Run the identical-warnings replay gate against the same reference inputs before and after changes to storage, data packing, or warning behavior. Report differences, including warning timing and ordering; do not accept them by loosening the gate.

Never commit credentials, private trip data, raw downloads, or generated record databases. Keep app and replay fixtures intact. Check the [source catalog](docs/data-sources/STATES.md) and the [model dataset terms](docs/results/datasets.md) before adding data or models. Report sensitive security issues privately via [SECURITY.md](SECURITY.md).

Project code is licensed under [MIT](LICENSE). The bundled RSCD-trained weights have [separate terms](ios/RydAR/MODEL_NOTICE.md).
