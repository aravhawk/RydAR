### WS17: dash-mode camera model (PR #25, `conrad/ws17-dash-model`)

Everything is measured by committed scripts on Kaggle T4 runs and local scoring; full tables with 95% intervals are in `docs/results/ws17-dash-model.{md,json}`. No labeled Arkansas data exists, so none of this is an Arkansas accuracy. Unevenness on RTK-Q is a quality-class proxy; rows labeled SYNTHETIC are camera effects, not recorded weather.

**License:** RSCD is CC BY-NC by its authors' site (thu-rsxd.com). Author permission to ship an RSCD-trained model was requested on 2026-11-29; no reply yet. Shipping an RSCD-trained model depends on permission. The variants that include RSCD are marked "CC BY-NC, needs author permission for shipping". The backup branch `conrad/integration-cleared-model` (`tools/make_cleared_branch.sh`) ships a model trained only on datasets whose publishers allow commercial reuse.

| Variant | Data | License status | RSCD test sequences (material / friction / unevenness) | Cleared test sets (mean of 6) | Size / latency proxy |
|---|---|---|---|---|---|
| Shipped `RoadSurface` (exact normalization) | RSCD only | CC BY-NC, needs author permission for shipping | 0.881 / 0.720 / 0.716 | 0.604 | 5.7 MB, 14 ms CPU |
| **Best overall** `b_repvit_m09` (RepViT-M0.9) | RSCD + 5 cleared datasets | CC BY-NC, needs author permission for shipping | 0.925 / 0.709 / 0.798 | 0.921 | 9.5 MB, 87 ms CPU |
| Alternative `b_mnv3_large` | RSCD + 5 cleared datasets | CC BY-NC, needs author permission for shipping | 0.911 / 0.732 / 0.793 | 0.917 | 8.8 MB, 23 ms CPU |
| RSCD only `r1_rscd_only` | RSCD only | CC BY-NC, needs author permission for shipping | 0.897 / 0.700 / 0.781 | 0.560 | 5.7 MB, 14 ms CPU |
| **Best cleared-only** `s2_student_kd_cleared` (MobileNetV4-Small, cleared teacher) | RTK, RTK-Q, Seasons, Loudoun gravel, weather-adverse | cleared data only | 0.780 / 0.535 / 0.475 | 0.915 | 5.5 MB, 14 ms CPU |

Gap between best overall and best cleared-only (mean of RSCD sequences, RSCD test days and cleared sets): 0.861 against 0.700, i.e. 0.161. It sits on RSCD-style data (+0.21 on the sequences, +0.26 on the test days) and on the two classes the app acts on: the cleared data has no real water, snow or ice, so the cleared-only model has zero recall for them (the best model finds water in 0.93 of sequence patches and snow/ice in 0.89 of test-day images) and a weak unevenness head. On the cleared test sets the two are level (+0.006).

Against the shipped model on sets it never trained on, every new model is far better: RTK held-out blocks 0.69 to 0.99+, RTK-Q material 0.80 to 1.00, Loudoun gravel 0.49 to 0.99, weather-adverse wet/dry 0.50 to 0.92; unpaved recall on RTK 0.06 to 1.00. On the RSCD sequences the gain is small and inside the intervals. One seed per variant; the mixed models span 0.839 to 0.861 in score, which is a near tie.

The model is the build-time constant `DashModelChoice.bundled` (`.best` on integration, `.clearedOnly` on the backup branch); `rydar.dashModelV2` is on by default and `RoadSurface.mlpackage` stays as the fallback on integration. Credits (RSCD, RTK, RTK-Q, Seasons, Loudoun, weather-adverse, backbone) are in Settings, About, Camera model credits. Reproduce: `ml/README.md` (WS17 section). Risks: the app gate keeps water/snow recall near 0.3 and severe near 0 for every model; the cleared-only model cannot see water or snow; conversion error of the RepViT package (0.017) is larger than the others and needs the Mac check.
