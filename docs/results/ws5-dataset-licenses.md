# Dataset licenses for the RydAR road-surface model

Checked 2026-11-28 against the pages linked in each row. This is an engineering reading of the published terms, not legal advice. The question for each row is whether images from the dataset, or a network trained on them, may go into a **free App Store app** (distributed to the public, with no charge to users).

**Ruling on RSCD (the most important row):** the authors' own official page governs, not the Mendeley, figshare, or Kaggle mirror pages. That page says RSCD is CC BY-NC, so RSCD is **research-only** here. Consequence: `ios/RydAR/RoadSurface.mlpackage` and its README text, which cite RSCD as CC BY 4.0, rest on a license claim the authors' site does not support. See "What this means" at the end.

The bar used here is conservative. "Usable" means the license text itself permits commercial use (or use by anyone for any purpose) with only attribution. A license that says non-commercial, research only, or registration limited to scientific bodies is **research-only**, even though a free app earns no money, because the app is distributed to the public by a project that may be entered into a competition, funded, or later monetized, and a store listing is not "personal experimentation". Where the text is silent, or I could not read the first-party text, the row is **unclear** and is treated as not usable until someone with standing asks the owner.

## Summary

| Dataset | License | Free App Store model OK? | Used in this repo |
|---|---|---|---|
| RSCD (all releases), per the authors' official site thu-rsxd.com | CC BY-NC ("only open to academic research, not for any commercial use") | **Research-only.** A model trained on it cannot ship in the app without the authors' written permission | Research experiments only (`rscd` adapter, Kaggle run); the already-shipped model was trained on it, see below |
| RTK (Road Traversing Knowledge), Brazil | CC BY 4.0 (Mendeley) | **Usable** with attribution; the LAPIX page states no license of its own | Yes (`rtk` adapter) |
| BDD100K | Berkeley BAIR Commons custom license | **Research-only**, commercial only for BDD/BAIR Commons members | No |
| Mapillary Vistas (v1.2, v2.0) | CC BY-NC-SA 4.0 per secondary sources; first-party page not readable from this machine | **Research-only** (unverified at source) | No |
| Mapillary street imagery (user uploads) | CC BY-SA 4.0 per image | **Unclear** (ShareAlike on a trained model is untested) | No |
| StreetSurfaceVis | CC BY-SA (images from Mapillary) | **Unclear** (same ShareAlike question) | No |
| RoadSaW and RoadSC (VISCODA) | CC BY-NC-SA 4.0 | **Research-only** | No |
| ACDC | ETH research license | **Research-only** | No |
| Dark Zurich | ETH research license (text not readable from this machine) | **Research-only** (assumed same family as ACDC; unverified) | No |
| Cityscapes | Custom non-commercial terms | **Research-only** | No |
| KITTI | CC BY-NC-SA 3.0 | **Research-only** | No |
| nuScenes / nuImages | CC BY-NC-SA 4.0 plus Motional terms | **Research-only** (commercial license sold separately) | No |
| StreetHazards (CAOS benchmark) | Code MIT; data license not stated in the repo | **Unclear**; also synthetic and has no road-surface labels | No |
| CaRINA | Code GPL v3 on GitHub; data license not found | **Unclear** | No |
| Kaggle "road surface" sets (RDD2022 mirror, "Road Surface Recognition", DatasetJalan, PVS) | Per uploader; not checked individually | **Unclear** | No |

Datasets with no road-surface labels (BDD100K weather tags, Cityscapes, ACDC, Dark Zurich, KITTI, nuScenes, Vistas) could only have supplied unlabeled road crops or "cant_tell" negatives, so skipping them costs little.

## Details and quotes

### RSCD (Tsinghua University, State Key Laboratory of Automotive Safety and Energy), all releases
- **Authoritative source: the authors' own site, https://thu-rsxd.com/ (the RSXD home page, which lists RSCD as part of RSXD).** Verbatim: "The RSXD (including RSCD and RSRD) is licensed under the permissive CC BY-NC. The datasets are released based on the resources of Tsinghua University, who possesses the complete copy right. The RSXD is only open to academic research, not for any commercial use." The dataset's own page, https://thu-rsxd.com/rscd/, carries no separate license and points to the same site.
- **Ruling: research-only.** Do not ship, or distribute with the app, any model trained on RSCD unless the authors grant commercial permission in writing. Contact on the paper: Yintao Wei, weiyt@tsinghua.edu.cn. Attribution required for research use: cite Zhao, He, Lv, Min, Wei, "A Comprehensive Implementation of Road Surface Classification for Vehicle Driving Assistance: Dataset, Models, and Deployment", IEEE T-ITS 24(8), 2023, doi 10.1109/TITS.2023.3264588, and the Data in Brief article (doi 10.1016/j.dib.2022.108483).
- For the record, other copies of the same data carry other labels: the authors' 2022 Mendeley and figshare deposits of the 370k release say CC BY 4.0 (the Data in Brief article itself is CC BY, which covers the article text); the Kaggle mirror says CC BY-NC 4.0; the old GitHub page says MIT. These are not relied on.
- Use in this repo: RSCD is used only for research experiments (training and measuring on Kaggle, docs/results/ws5-surface-model.md). The `rscd` adapter in `ml/datasets.py` is marked research-only for that reason.

### RTK, Road Traversing Knowledge (UFSC, Brazil)
- Source: https://data.mendeley.com/datasets/hssswvmjwf , licence line: "CC BY 4.0". 701 images (352x288), 12 segmentation classes including roadAsphalt, roadPaved, roadUnpaved, captured "in good weather and daylight conditions" in Santa Catarina.
- Project page https://lapix.ufsc.br/pesquisas/projeto-veiculo-autonomo/datasets/ states no license; it asks for citation: Rateke, Justen, von Wangenheim, "Road Surface Classification with Images Captured From Low-cost Cameras - Road Traversing Knowledge (RTK) Dataset", RITA 2019, doi 10.22456/2175-2745.91522, and Rateke and von Wangenheim, Autonomous Robots 2021, doi 10.1007/s10514-020-09964-3.
- **Usable** with attribution under CC BY 4.0. The authors' GitHub code (thiagortk/Road-Surface-Classification) is GPL v3; that covers their code, and this repo does not use it.
- Limits: tiny, daytime and clear weather only, no friction or unevenness labels. It contributes material (paved vs unpaved) only.

### BDD100K (UC Berkeley)
- Source: https://doc.bdd100k.com/license.html . Code is BSD 3-Clause; the data and labels are under the Regents' license:
  "Permission to use, copy, modify, and distribute this software and its documentation for educational, research, and not-for-profit purposes, without fee and without a signed licensing agreement; and permission to use, copy, modify and distribute this software for commercial purposes (such rights not subject to transfer) to BDD and BAIR Commons members and their affiliates, is hereby granted ... Contact The Office of Technology Licensing, UC Berkeley ... for commercial licensing opportunities."
- **Research-only** for us (not a BAIR Commons member). BDD100K has weather, scene, and time-of-day tags, but they describe the sky and setting, not the road surface, so they would not have been valid labels for the friction head anyway.

### Mapillary Vistas (Mapillary / Meta)
- First-party page https://www.mapillary.com/dataset/vistas returned an error to this machine. A Hugging Face mirror (https://huggingface.co/datasets/candylion/mapillary-vistas-v2) states: "This dataset is provided under the Creative Commons Attribution NonCommercial Share Alike (CC BY-NC-SA) license ... Use for research and non-commercial purposes only". Other papers cite Vistas as CC BY-NC-SA 4.0. **Research-only, not verified at the source.**

### Mapillary street-level imagery and StreetSurfaceVis
- https://help.mapillary.com/hc/en-us/articles/115001770409 : "All images on Mapillary are shared under a CC-BY-SA license". Required attribution example: 'Title <link to image> by "username" <link to profile>, licensed under CC-BY-SA'.
- StreetSurfaceVis (https://zenodo.org/records/11449977, 9,122 images, Germany): "User-generated images are shared by Mapillary under the CC-BY-SA License ... License: CC-BY-SA". It has asphalt, concrete, paving stones, sett, unpaved with quality grades, so it would fill the unpaved gap well.
- CC BY-SA permits commercial use. The open question is ShareAlike: it applies to adapted material, and whether a trained network is an adaptation of its training images is not settled in law. A model that had to be released under CC BY-SA would conflict with shipping it in an app. The existing README already excludes it. **Unclear, treated as not usable** until a person with legal standing decides. A bit of evidence for either answer is not something I could verify.

### RoadSaW and RoadSC (VISCODA GmbH, Hannover)
- Sources: https://viscoda.com/index.php/de/downloads-de/roadsaw-dataset-de and .../roadsc-datset-de : "RoadSaW Dataset by VISCODA GmbH is licensed under CC BY-NC-SA 4.0." **Research-only.** (They are the best-matched data: surface and wetness by camera. If the team wants them, ask VISCODA for a commercial license.)

### ACDC (ETH Zurich)
- Source: https://acdc.vision.ee.ethz.ch/license :
  "1.1 The Dataset is made freely available to academic and non-academic entities for non-commercial purposes only (such as academic research, teaching, scientific publications, or personal experimentation)."
  "2.3 ... It is permissible to distribute derivative works in as far as they are abstract representations of the Dataset (such as models trained on it ...)"
  "2.4 You shall not use the Dataset or any derivative work for commercial purposes as, for example, licensing or selling the data, or using the Dataset with a purpose to procure a commercial gain."
- **Research-only.** Required: cite the ACDC papers.

### Dark Zurich (ETH Zurich)
- A CodaLab page refers to a "License agreement for the Dark Zurich dataset" that I could not open from this machine. Same lab and same license family as ACDC. **Research-only, unverified at the source.**

### Cityscapes
- Source: https://www.cityscapes-dataset.com/ : "This Cityscapes Dataset is made freely available to academic and non-academic entities for non-commercial purposes such as academic research, teaching, scientific publications, or personal experimentation." Terms of Use (https://www.cityscapes-dataset.com/license/) 3.2: "Only persons affiliated with a body that pursues scientific interests are authorized to use the portal." 4.1: use is "limited in content to the intended scientific purposes of use". **Research-only.**

### KITTI
- Source: https://www.cvlibs.net/datasets/kitti/ : "All datasets and benchmarks on this page are copyright by us and published under the Creative Commons Attribution-NonCommercial-ShareAlike 3.0 License." **Research-only.**

### nuScenes and nuImages (Motional)
- Source: https://www.nuscenes.org/terms-of-use : "available for non-commercial use ... Unless specifically labeled otherwise, these Datasets are provided to You under a Creative Commons Attribution-NonCommercial-ShareAlike 4.0 International Public License ... with the additional terms included herein." Commercial use needs a separate agreement. **Research-only.**

### StreetHazards / CaRINA / Kaggle sets
- StreetHazards (https://github.com/hendrycks/anomaly-seg): repo is MIT; it is a synthetic anomaly-segmentation set with no road-surface labels, and I found no separate data license. **Unclear, not useful.**
- CaRINA (http://www.lrm.icmc.usp.br/dataset/, repo lrmicmc/dataset): the repo's "Codes License" is GPL v3; the dataset page did not load and I found no data license. **Unclear.**
- Kaggle road-surface uploads (e.g. RDD2022 mirror, "Road Surface Recognition Dataset", DatasetJalan, PVS): each uploader sets its own license and many are re-uploads. I did not clear any of them. **Unclear.** The Kaggle RSCD mirror shows how a mirror can disagree with the original.

## What this means
- **Only RTK is cleared for the app**, and it is tiny (701 daytime images, material only). Everything else useful is research-only or unclear.
- **The shipped `RoadSurface.mlpackage` was trained on RSCD**, which the authors' site restricts to academic research. Before an App Store release the project must do one of: get written commercial permission from the RSCD authors (weiyt@tsinghua.edu.cn), retrain on data it has the right to use (its own labeled Arkansas video is the cleanest source, see ml/labeling/; RoadSaW/RoadSC from VISCODA can be licensed commercially on request), or ship without the learned model. `ml/README.md` and the `convert_coreml.py` model description still cite RSCD as CC BY 4.0; those sentences are corrected in this PR.
- RSCD stays in this repo as a research dataset: the Kaggle training and the measurements in docs/results/ws5-surface-model.md use it, and say so.
- Adding a dataset means writing an adapter and first putting a row in this file. Do not point `--dataset` at a research-only set when the checkpoint is meant for the app.
