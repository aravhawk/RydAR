# Engineering reports

Start with the [consolidated results](../CONRAD_RESULTS.md) for the headline numbers and reproduction commands. These topic reports hold the details, with adjacent JSON where available.

## Topic reports

### Warnings and replay

- [Compact format](compact-format.md)
- [Radius accuracy](radius-accuracy.md)
- [Curve match accuracy](curve-match-accuracy.md)
- [Haden grouped warnings](haden-grouped-warnings.md)
- [Drive corpus and engine stress](drive-corpus.md)
- [Personalization](personalization.md)
- [Study mode](study-mode.md)

### Road data

- [Nationwide osm](nationwide-osm.md)
- [Published curve counts](published-curve-counts.md)
- [Authoritative road inventories](authoritative-road-inventories.md)
- [State build fanout](state-build-fanout.md)
- [National provenance](national-provenance.md)
- [Road-source licensing](app-licensing.md)
- [Arkansas shipped vs. live records](ar-regression.md)
- [Arkansas continuity](arkansas-continuity.md)
- [Offline US format](offline-us-format.md)
- [National offline validation](national-offline-validation.md)

### Camera models

- [Surface model](surface-model.md)
- [Surface model, eight-epoch run](surface-model-8ep.md) ([archived JSON](../archive/results/surface-model-8ep.json))
- [Surface dataset licenses](surface-dataset-licenses.md)
- [Dash model](dash-model.md)
- [Datasets](datasets.md)
- [Error analysis](error-analysis.md)
- [Smoke test](smoke-test.md)
- [Smoke eval format example](smoke-eval-format-example.md)

### Road geometry models

- [BendAhead: bends where drivers slow before entry (sealed AV2 result: model does not beat the fixed rule; fallback ships)](../../ml/bendahead/README.md)

### Verification and web

- [Hosted macOS verification](hosted-macos.md)
- [Real-Mac verification](real-mac.md)
- [Web redesign](web-redesign.md)
- [Pass service security](pass-service-security.md)
- [Advisory-sign dataset search](kaggle-search.md)

## Former paths

These are the report names used in earlier reviews. Data files retained beside their reports use the same new basename when one exists.

| Former report | Current report |
| --- | --- |
| `docs/results/ws1-compact-format.md` | [compact-format.md](compact-format.md) |
| `docs/results/ws10-app-licensing.md` | [app-licensing.md](app-licensing.md) |
| `docs/results/ws10-ar-regression.md` | [ar-regression.md](ar-regression.md) |
| `docs/results/ws10-arkansas-continuity.md` | [arkansas-continuity.md](arkansas-continuity.md) |
| `docs/results/ws10-authoritative.md` | [authoritative-road-inventories.md](authoritative-road-inventories.md) |
| `docs/results/ws10-national-provenance.md` | [national-provenance.md](national-provenance.md) |
| `docs/results/ws10c-fanout.md` | [state-build-fanout.md](state-build-fanout.md) |
| `docs/results/ws11-conflated-national.md` | [national-offline-validation.md](national-offline-validation.md) |
| `docs/results/ws11-offline-us.md` | [offline-us-format.md](offline-us-format.md) |
| `docs/results/ws12-personalization.md` | [personalization.md](personalization.md) |
| `docs/results/ws15-match-accuracy.md` | [curve-match-accuracy.md](curve-match-accuracy.md) |
| `docs/results/ws17-dash-model.md` | [dash-model.md](dash-model.md) |
| `docs/results/ws17-datasets.md` | [datasets.md](datasets.md) |
| `docs/results/ws17-error-analysis.md` | [error-analysis.md](error-analysis.md) |
| `docs/results/ws18-mac-ci.md` | [hosted-macos.md](hosted-macos.md) |
| `docs/results/ws19-mac.md` | [real-mac.md](real-mac.md) |
| `docs/results/ws2-kaggle-search.md` | [kaggle-search.md](kaggle-search.md) |
| `docs/results/ws2-radius-accuracy.md` | [radius-accuracy.md](radius-accuracy.md) |
| `docs/results/ws21-haden.md` | [haden-grouped-warnings.md](haden-grouped-warnings.md) |
| `docs/results/ws3-nationwide.md` | [nationwide-osm.md](nationwide-osm.md) |
| `docs/results/ws4-counts.md` | [published-curve-counts.md](published-curve-counts.md) |
| `docs/results/ws5-dataset-licenses.md` | [surface-dataset-licenses.md](surface-dataset-licenses.md) |
| `docs/results/ws5-smoke-eval-format-example.md` | [smoke-eval-format-example.md](smoke-eval-format-example.md) |
| `docs/results/ws5-smoke-test.md` | [smoke-test.md](smoke-test.md) |
| `docs/results/ws5-surface-model-8ep.md` | [surface-model-8ep.md](surface-model-8ep.md) |
| `docs/results/ws5-surface-model.md` | [surface-model.md](surface-model.md) |
| `docs/results/ws6-study-mode.md` | [study-mode.md](study-mode.md) |
| `docs/results/ws7-security.md` | [pass-service-security.md](pass-service-security.md) |
| `docs/web-redesign.md` | [web-redesign.md](web-redesign.md) |

The two temporary consolidated-results excerpts were folded into the [consolidated results](../CONRAD_RESULTS.md). The compact-format generated preview is reproducible in the replay work directory.
