# Dataset licenses for the RydAR road-surface model

Checked 2026-11-28 against the pages linked in each row. This is an engineering reading of the published terms, not legal advice. The question for each row is whether images from the dataset, or a network trained on them, may go into a **free App Store app** (distributed to the public, with no charge to users).

The bar used here is conservative. "Usable" means the license text itself permits commercial use (or use by anyone for any purpose) with only attribution. A license that says non-commercial, research only, or registration limited to scientific bodies is **research-only**, even though a free app earns no money, because the app is distributed to the public by a project that may be entered into a competition, funded, or later monetized, and a store listing is not "personal experimentation". Where the text is silent, or I could not read the first-party text, the row is **unclear** and is treated as not usable until someone with standing asks the owner.

## Summary

| Dataset | License | Free App Store model OK? | Used in this repo |
|---|---|---|---|
| RSCD, Mendeley/figshare 370k release | CC BY 4.0 | **Usable** with attribution (but see the Kaggle mirror note) | Yes (existing model, and `ml/datasets.py` `rscd`) |
| RSCD / RSXD million-image release | CC BY-NC | **Research-only** | No |
| RSCD Kaggle mirror | CC BY-NC 4.0 (as listed on the Kaggle page) | **Research-only** (conflicts with the Mendeley page; use Mendeley) | No |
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

### RSCD (Tsinghua University), 370k Mendeley/figshare release
- Source: https://data.mendeley.com/datasets/w86hvkrzc5 and https://figshare.com/articles/dataset/Road_Surface_Image_Dataset_with_Detailed_Annotations_for_Driving_Assistance/20424582
- Both pages list: "Licence CC BY 4.0". Paper: Data in Brief, doi 10.1016/j.dib.2022.108483.
- CC BY 4.0 permits commercial use and adaptation. **Required:** attribution (name the creators, link the license, say if changes were made) and a citation. Put the DOI 10.17632/w86hvkrzc5 and the paper in the app's acknowledgements.
- Conflicting statements exist. The Kaggle mirror (https://www.kaggle.com/datasets/ztsrxh/rscdroad-surface-classification-dataset) lists "Attribution-NonCommercial 4.0 International (CC BY-NC 4.0)". The GitHub repo ztsrxh/RSCD-Road_Surface_Classification_Dataset lists MIT and says it moved to the new website. The authors' site, https://thu-rsxd.com/, says: "The RSXD (including RSCD and RSRD) is licensed under the permissive CC BY-NC. ... The RSXD is only open to academic research, not for any commercial use." That statement is about the million-image RSXD release. **Risk:** the same authors describe their dataset family as non-commercial on one page and CC BY 4.0 on Mendeley. This repo relies on the Mendeley/figshare CC BY 4.0 grant for the 370k release it downloads, and nothing else. If the project wants certainty before a store release, email the authors and ask them to confirm CC BY 4.0 for the 370k Mendeley release in writing.

### RSCD/RSXD million-image release
- Source: https://thu-rsxd.com/ . Quote above. **Research-only.** Not used.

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

## What this means for the code
`ml/datasets.py` only ships adapters for the two datasets cleared above plus the team's own labeled drives:

- `rscd` (CC BY 4.0, 370k release only)
- `rtk` (CC BY 4.0)
- `manifest` (frames the team labels itself with `ml/labeling/`; Arkansas video the team recorded is the cleanest data of all)

Adding another dataset means writing an adapter and first putting a row in this file. Do not point `--dataset` at any research-only set when the checkpoint is going into the app.
