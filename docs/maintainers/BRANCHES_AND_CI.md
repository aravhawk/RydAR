# Branches and CI

`main` is the canonical branch. Open a pull request from a topic branch and use the checks for its exact head. The [CI workflow](../../.github/workflows/ci.yml) runs web, Python, ML, privacy and doc checks on Ubuntu. Only PRs to `main` that touch iOS build inputs use one macOS job on one simulator for the complete iOS unit suite. Pushes to `main` use no macOS runner.

Run heavy checks from the shell on Arav’s Mac first. Use hosted macOS only on request, never automatically for the full simulator matrix, readiness, upgrades, archives or soak. For equivalent selectors and artifacts, use the archived [build 8 hosted definitions](https://github.com/aravhawk/RydAR/tree/bc623e909595282ab4df42a1a880c8decb7ff676/.github/workflows) as a reference, not as the current checkout pin.

- UI, readiness and older-runtime checks: use the [system simulator commands](ios-system-simulator.md#reproduce) and `tools/ci/run_ui_tests.sh` against the exact candidate.
- Installed upgrades: on separate fresh simulators, run `bash tools/ci/run_installed_upgrade.sh "$UDID" v1`, `v2` or `v201` (2.0.1 build 9, the version users upgrade to 3.0 from). For unsigned archive and device review, follow the [release runbook](release-runbook-v2.md) and [on-device checklist](mac-checklist.md).
- Soak: follow the [release soak guide](release-soak-v2.md). On Linux, run `bash tools/ci/drive_corpus.sh build/drive-corpus` for Arkansas warning and fault checks. Use the [drive corpus](drive-corpus.md) and [replay tool](../../tools/replay/README.md) for national parity and fault reproduction.

The tag `backup/cleared-model` preserves the tested cleared-only dash model snapshot. Check publisher terms independently before distributing models or road data.
