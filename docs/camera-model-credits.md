# Dash camera model credits text

Credits for Settings → About → Camera model credits on integration, which bundles the RSCD-trained model.

- Road Surface Classification Dataset (RSCD): Zhao et al., *IEEE Transactions on Intelligent Transportation Systems*, 2023, doi [10.1109/TITS.2023.3264588](https://doi.org/10.1109/TITS.2023.3264588).
- Road Traversing Knowledge (RTK), Universidade Federal de Santa Catarina, [CC BY 4.0](https://data.mendeley.com/datasets/hssswvmjwf).
- Road Traversing Knowledge for Quality Classification (RTK-Q), Universidade Federal de Santa Catarina, [CC BY 4.0](https://data.mendeley.com/datasets/ffwgjdfn86).
- Unpaved and Paved Road Surface with Seasons, Bhutad and Patil, [CC BY 4.0](https://data.mendeley.com/datasets/tj2m7zz4rg).
- Gravel Roads of Loudoun County, Virginia, Kroeker, [MIT](https://www.kaggle.com/datasets/goldfinch/cycling-images).
- Weather Adverse Road Defect, Pareja Prieto, [Apache 2.0](https://www.kaggle.com/datasets/lauraparejaprieto/weather-adverse-road-defect-semantic-segmentation).

- RepViT-M0.9 (the model in use on the main path), Wang et al., RepViT: Revisiting Mobile CNN From ViT Perspective, CVPR 2024; timm weights, Apache 2.0.
- MobileNetV4-Conv-Small (the cleared-only model), Qin et al., MobileNetV4: Universal Models for the Mobile Ecosystem, ECCV 2024; timm weights, Apache 2.0.

The Settings, About, Camera model credits screen (`DashCreditsScreen`) already shows these from `DashCredits`; the RSCD entry appears only when `DashModelChoice.bundled` is `.best`.

RSCD is CC BY-NC according to the authors' site, so the weights are non-commercial. On 2026-12-01, dataset author Dr. Tong Zhao gave written permission to use the model only in RydAR, which is free; that permission does not cover commercial use. See docs/CREDITS_TEXT.md for the canonical wording. The app (Settings, About, Camera model credits, English and Spanish) and the how-it-works page on the website say this. See the [model notice](../ios/RydAR/MODEL_NOTICE.md) and [dataset provenance](results/datasets.md).
