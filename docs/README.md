# RydAR documentation

Start with [release status](RELEASE_STATUS.md): what is public (2.0.1), what is a candidate (3.0), and the evidence for each.

## Product and app behavior

- [Release status, v3 loop, comparisons and claims we must not make](RELEASE_STATUS.md)
- [What RydAR does when conditions are not ideal](DRIVING_CONDITIONS.md): GPS loss, background, low volume, junctions, units, accessibility
- [Parent features and Teen mode](PARENT_FEATURES.md)
- [On-device personalization](PERSONALIZATION.md)
- [Pilot study protocol](STUDY_PROTOCOL.md)
- [v3 product loop: Curve Brief, Offline Drive, Trip Recap](V3_PRODUCT_LOOP.md), the [two-bend demo recording guide](maintainers/v3-demo-recording.md), and the [v3 Spanish review](maintainers/v3-spanish-review.md)

## Road data and nationwide coverage

- [Data, counts and licenses](DATA_AND_LICENSES.md): which curve count to quote, sources, coverage words
- [State data sources](data-sources/STATES.md) and [machine-readable catalog](data-sources/states.json)
- [Conflated state build tools](../tools/sources/README.md)
- [State packs and hosting](NATIONWIDE.md), [offline national file](OFFLINE_US.md), and [road data updates](DATA_UPDATES.md)
- [Source licensing and exclusions](results/app-licensing.md), [provenance and retention](results/national-provenance.md), and [state build ledger](results/state-build-fanout.md)

## Camera models

- [Training, evaluation, and conversion](../ml/README.md)
- [Dash model comparison](results/dash-model.md), [dataset terms](results/datasets.md), and [camera model credits](camera-model-credits.md)
- [Canonical RSCD credits in English and Spanish](CREDITS_TEXT.md)

The project code is under the [Apache License 2.0](../LICENSE). The [bundled RSCD-trained camera model weights](../ios/RydAR/MODEL_NOTICE.md) are licensed under CC BY-NC for non-commercial use, not under Apache 2.0.

## Privacy, security, and release

- [Privacy, Teen mode, and release consistency](privacy/teen-and-release.md)
- [Security and private vulnerability reporting](../SECURITY.md)
- [App Store listing draft](app-store-copy.md)

## Engineering results

- [Consolidated results and reproduction commands](CONRAD_RESULTS.md)
- [Drive corpus and engine stress results](results/drive-corpus.md)
- [Blue Ridge range-gap design and speech timing](results/blue-ridge-gap-design.md)
- [Overlapping grouped advisories and Blue Ridge continuation](results/grouped-advisory-overlap.md)
- [Fault triage and blocking Arkansas replay policy](results/fault-gate-triage.md)
- [Fault coverage misses on the frozen v2 engine](results/fault-coverage-misses.md)
- [Topic reports and former names](results/README.md)
- [iOS drive system behavior](results/ios-system-behavior.md)
- [Simulator memory safety and iPhone headroom estimate](results/memory-safety.md)
- [Why v2 stays quiet on two bends at a constant 56 mph](results/v3-quiet-bends-56mph.md)

## Maintainers

- [Docs verification on a clean checkout of `1b83d0c`](maintainers/docs-verification-1b83d0c.md) and the [v3 release notes and screenshot checklist](maintainers/release-assets-checklist.md)

- [v2.0.0 release runbook](maintainers/release-runbook-v2.md)
- [v2.0.0 release readiness](maintainers/release-readiness-v2.md)
- [Run the Release simulator soak](maintainers/release-soak-v2.md)
- [Mac and iPhone checklist](maintainers/mac-checklist.md) and [App Store checklist](maintainers/app-store-checklist.md)
- [Run the iOS drive system simulator checks](maintainers/ios-system-simulator.md)
- [Drive corpus replay contract](maintainers/drive-corpus.md)
- [Integration merge audit](maintainers/MERGE_AUDIT.md) and [branch and CI notes](maintainers/BRANCHES_AND_CI.md)
- [Netlify credits and site release batching](maintainers/netlify-credits.md)
- [Issue #17 engineering notes](maintainers/issue-17/README.md) and [contributing guide](../CONTRIBUTING.md)
