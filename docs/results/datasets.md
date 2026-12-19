# WS17 datasets and licenses

Every license below is read from the publisher's own page (URL in the table), checked on 2026-11-29. This file records the publishers’ terms. Integration bundles the RSCD-trained RepViT; see the [model notice](../../ios/RydAR/MODEL_NOTICE.md) for attribution and the MIT carve-out.

Status key: **CLEARED** = the publisher's own page grants commercial reuse (CC BY 4.0, CC0, MIT, Apache 2.0). **RESEARCH-ONLY** = the publisher says non-commercial. **UNCLEAR** = the page is ambiguous, restricts reuse, or the content has third-party provenance; not used in any cleared variant.

## Used in training or testing

| Dataset | License, as the publisher states it | Publisher page | Status | Used for | Size |
|---|---|---|---|---|---|
| **RSCD** (Road Surface Classification Dataset, Tsinghua) | The authors' site thu-rsxd.com: "The RSXD (including RSCD and RSRD) is licensed under the permissive CC BY-NC ... The RSXD is only open to academic research, not for any commercial use." The Mendeley deposit says CC BY 4.0, but the authors' own site is the authoritative source and says non-commercial. | https://thu-rsxd.com , https://data.mendeley.com/datasets/w86hvkrzc5 | **RESEARCH-ONLY (non-commercial training data (CC BY-NC))** | RSCD-trained variants, including the integration default: train (44 days), validation (9 days), test days (9 days), 12 official test sequences | 6.04 GB; 370,151 train-set images, 62 capture days; 77,949 sampled for train |
| **RTK** (Road Traversing Knowledge, UFSC Brazil) | "Licence CC BY 4.0" | https://data.mendeley.com/datasets/hssswvmjwf | CLEARED | train and held-out blocks (material) | 101.6 MB; 701 usable frames (material label from the segmentation mask, lower-center crop) |
| **RTK-Q** (Road Traversing Knowledge for Quality Classification, UFSC) | "Licence CC BY 4.0" | https://data.mendeley.com/datasets/ffwgjdfn86 | CLEARED | train, validation, test (material; unevenness is a PROXY: good = smooth, regular = slight, bad = severe) | 208.7 MB; 6,297 frames |
| **Dataset of Unpaved and Paved Road Surface with Seasons** (Bhutad, Patil) | "Licence CC BY 4.0" | https://data.mendeley.com/datasets/tj2m7zz4rg | CLEARED | train, validation, test (material); only the 4,242 "Final" 512x512 images; rainy and summer folders are a slice column, not a wet label | 5.45 GB zip (8,484 images + videos) |
| **Gravel Roads of Loudoun County Virginia** (Kroeker, Kaggle goldfinch/cycling-images) | Kaggle license field: MIT | https://www.kaggle.com/datasets/goldfinch/cycling-images | CLEARED | train, validation, test (material: gravel folder = unpaved, pavement folder = paved) | 197 MB; 861 gravel + 775 pavement stills (the "car" folder is not used) |
| **Weather Adverse Road Defect** (Pareja Prieto, Kaggle) | Kaggle license field: Apache 2.0 | https://www.kaggle.com/datasets/lauraparejaprieto/weather-adverse-road-defect-semantic-segmentation | CLEARED | train, validation, test (friction: dry or wet; "half" is masked) | 141 MB; 335 frames (180 wet, 98 dry, 57 half) |

## Backbone weights (ImageNet pretraining)

All candidate backbones are the timm checkpoints trained on ImageNet-1k (one on ImageNet-21k). The license is the Hugging Face model card's license tag (https://huggingface.co/timm/<name>). The ImageNet data's own terms are separate and are not a license for the weights; this is the same position as every app that ships an ImageNet-pretrained network, and it is recorded here, not resolved.

| Backbone (timm name) | Weights license | Used |
|---|---|---|
| mobilenetv4_conv_small.e2400_r224_in1k (baseline) | Apache-2.0 | yes |
| mobilenetv4_conv_medium.e500_r256_in1k | Apache-2.0 | yes |
| tf_efficientnet_lite0.in1k | Apache-2.0 | yes |
| mobilenetv3_large_100.ra_in1k | Apache-2.0 | yes |
| repvit_m0_9.dist_450e_in1k | Apache-2.0 | yes |
| convnext_atto.d2_in1k | Apache-2.0 | yes |
| edgenext_xx_small.in1k | MIT | yes |
| tf_efficientnetv2_s.in21k_ft_in1k (teacher only) | Apache-2.0 | yes, never in the app |
| mobilevit_xxs.cvnets_in1k | "other" (Apple ML-CVNets license) | **not used**: non-permissive tag |
| fastvit_t8.apple_in1k | "other" (Apple ML-FastViT license) | **not used**: non-permissive tag |

## Considered and not used

| Dataset | License, as the publisher states it | Why not |
|---|---|---|
| RoadSaW (VISCODA, wet/snow/dry, 12 classes) | "RoadSaW Dataset by VISCODA GmbH is licensed under CC BY-NC-SA 4.0." (https://viscoda.com/index.php/de/downloads-de/roadsaw-dataset-de) | Non-commercial. |
| RoadSC (VISCODA, snow coverage) | Same publisher, same license family (https://www.viscoda.com/index.php/en/downloads-en/roadsc-dataset) | Non-commercial; not individually re-read. |
| StreetSurfaceVis (Zenodo 11449977, 9,122 German street images) | Zenodo license field: cc-by-sa-4.0; images are Mapillary user uploads under CC-BY-SA ("User-generated images are shared by Mapillary under the CC-BY-SA License") | UNCLEAR: ShareAlike. Whether a trained model is an adaptation that must be shared alike is a legal question for Arav; not in any cleared variant. |
| RWVC-BDD100K (road wet/dry/snowy labels on BDD100K frames) | Repository license: GNU GPL v3.0 (labels only) | The images are BDD100K, whose own license is separate and not commercial-clear; labels under GPL. Not used. |
| Extreme-Road-Image-Dataset (ice, snow, waterlogged, GitHub sean-shiyuez) | LICENSE file: BSD 3-Clause; README: "provided under an open license for research purposes" | UNCLEAR: the README restricts it to research. Would be the best cleared-looking snow/ice source; needs a clarifying question to the author. |
| IEEE DataPort "Road Surface Recognition Image" (asphalt, gravel, wading, snowy; 148 MB) | "License: Creative Commons Attribution" (https://ieee-dataport.org/documents/road-surface-recognition-image) | CLEARED by the page, but I did not download it: IEEE DataPort files normally need a free account and a signed link, which a Kaggle notebook cannot get (not verified for this dataset). The best lead for cleared water and snow examples; a person with an account could download the four zips. |
| Kaggle nuidelirina/road-types (asphalt, dirt, snow dashcam frames, 24.7 GB) | Kaggle license field: Open Database / Database Contents | UNCLEAR: the description says the frames were taken from YouTube dashcam videos, so the uploader may not hold the rights to the contents. |
| NTNU Norway low-volume road images with roughness and panel ratings | "License/Data Use Agreement: CC0 1.0" (https://dataverse.no/dataset.xhtml?persistentId=doi:10.18710/EHMQU7) | CLEARED, not used yet: one 17 km road, labels are panel ratings and IRI, not our three heads. A candidate for an unevenness proxy. |
| BDRoad-Sense, BDRS2025, Multi-class pothole (Mendeley, Bangladesh) and FCDD (UFSC, 500 segmentation frames of asphalt, dirt and sand) | Each page: "Licence CC BY 4.0" | CLEARED, not used: damage categories (pothole, crack, manhole) rather than surface material, friction or ride roughness; FCDD is 500 frames. |
| comma2k19 (33 h of highway commute video) | MIT (repository LICENSE; Hugging Face tag mit) | CLEARED but unlabeled: a source for self-training or sequence tests once a cleared teacher exists; not used yet. |
| Kaggle wjybuqi/weathertime-classification-with-road-images | Kaggle license field: CC0 | Weather and time of day, not road-surface labels. |
| UQTR snowy road images (Kaggle tosasato) | CC BY-NC 4.0 | Non-commercial. |

## What the cleared data can and cannot teach

| Head | Cleared labels | Size | Gap |
|---|---|---|---|
| material (paved or unpaved) | RTK, RTK-Q, Seasons, Cycling | about 13,000 images from four countries or regions | Daytime and clear weather in most of it. No night, no wet unpaved. |
| friction (dry, wet, water, snow/ice) | Weather Adverse (dry versus wet only) | 278 labeled frames | **No cleared water or snow/ice at scale.** A cleared-only model cannot learn the two classes the app acts on. |
| unevenness (smooth, slight, severe) | RTK-Q quality as a proxy | 6,297 frames | The proxy is surface quality (cracks, potholes), not ride roughness; its fit to RSCD's definition is unmeasured. |

Counts after the train, validation and test cut are in `ml/ws17` run output (`cleared_report.json`) and in docs/results/dash-model.md.

## Re-check of the two Kaggle-hosted cleared sets (2026-11-30)

Read again through the Kaggle API (dataset metadata): goldfinch/cycling-images lists license MIT and has no description or source text, so the license field is all there is (the stills come from a cyclist's GoPro rides on public roads; nothing in the metadata says more about the rights to the footage). lauraparejaprieto/weather-adverse-road-defect-semantic-segmentation lists apache-2.0 and a description that says the footage is the author's own anonymized GoPro recordings made for a Master's thesis. The MIT entry is the thinner one; if the provenance of the cycling frames matters for shipping, ask the uploader. Both are used by every WS17 variant that uses cleared data, including the cleared-only candidate.

## BendAhead (road geometry, research build only)

| Dataset | License, as the publisher states it | Publisher page | Status | Used for |
|---|---|---|---|---|
| **Argoverse 2 Motion Forecasting** (Argo AI) | CC BY-NC-SA 4.0, plus the Argoverse terms of use. Not re-read for this entry: the build sandbox had no network. | https://www.argoverse.org | **RESEARCH-ONLY** (non-commercial, ShareAlike) | BendAhead training (Austin, Detroit, Miami, Palo Alto) and the sealed test (Pittsburgh, Washington, D.C.); see [ml/bendahead/README.md](../../ml/bendahead/README.md) |

BendAhead weights trained on it stay in the research build. `ml/bendahead/export.py` refuses `--public` and refuses to write under `ios/`. Whether ShareAlike reaches the trained weights is the same open question as for StreetSurfaceVis above.
