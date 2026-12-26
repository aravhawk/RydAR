# Camera model notice

`RoadSurfaceV2.mlpackage` bundles the default RepViT-M0.9 model (`b_repvit_m09`). `RoadSurface.mlpackage` is the older fallback. On `conrad/integration`, both contain weights trained on the Road Surface Classification Dataset (RSCD), which its [authors publish under CC BY-NC](https://thu-rsxd.com/) for non-commercial use.

The bundled RSCD-trained camera model weights are licensed under CC BY-NC for non-commercial use, not under the repository's [Apache 2.0 license](../../LICENSE).

On 2026-12-01, RSCD dataset author Dr. Tong Zhao gave written permission to use the model in the free RydAR app only. The permission does not cover commercial use.

Credit: Zhao et al., *IEEE Transactions on Intelligent Transportation Systems*, 2023, DOI [10.1109/TITS.2023.3264588](https://doi.org/10.1109/TITS.2023.3264588). See the [canonical English and Spanish credits](../../docs/CREDITS_TEXT.md).

The default model also uses these datasets:

| Dataset | Credit | Terms |
| --- | --- | --- |
| [Road Traversing Knowledge (RTK)](https://data.mendeley.com/datasets/hssswvmjwf) | Universidade Federal de Santa Catarina | CC BY 4.0 |
| [RTK-Q](https://data.mendeley.com/datasets/ffwgjdfn86) | Universidade Federal de Santa Catarina | CC BY 4.0 |
| [Unpaved and Paved Road Surface with Seasons](https://data.mendeley.com/datasets/tj2m7zz4rg) | Bhutad and Patil | CC BY 4.0 |
| [Gravel Roads of Loudoun County, Virginia](https://www.kaggle.com/datasets/goldfinch/cycling-images) | Kroeker | MIT |
| [Weather Adverse Road Defect](https://www.kaggle.com/datasets/lauraparejaprieto/weather-adverse-road-defect-semantic-segmentation) | Pareja Prieto | Apache 2.0 |

RepViT-M0.9: Wang et al., CVPR 2024; [timm backbone weights](https://huggingface.co/timm/repvit_m0_9.dist_450e_in1k), Apache 2.0. The tag `backup/cleared-model` preserves the cleared-only MobileNetV4-Conv-Small variant (Qin et al., ECCV 2024; [timm backbone weights](https://huggingface.co/timm/mobilenetv4_conv_small.e2400_r224_in1k), Apache 2.0). See the [dataset and backbone provenance](../../docs/results/datasets.md).
