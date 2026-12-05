"""Dataset registry. Each adapter maps one dataset's labels to the three heads.

A head a dataset does not label is MASK (-1): the loss ignores it and the
metrics skip it. It is never the cant_tell class. Add a dataset by writing an
adapter and registering it in ADAPTERS. Licenses for every dataset considered
are in docs/results/surface-dataset-licenses.md. Only datasets marked usable there
may be added to a training run for the shipped model.

Adapters
  rscd      RSCD class folders. RESEARCH-ONLY per the authors' site (CC BY-NC); a model
            trained on it must not ship without their permission. Same mapping as
            labels.parse_folder.
  rtk       RTK, Santa Catarina Brazil (CC BY 4.0). Segmentation masks become a
            material label for the lower-center road crop. Friction and
            unevenness are masked.
  manifest  A CSV in the labeling tool's export format (see ml/labeling/). This
            is how Arkansas frames enter training or evaluation.

Run `python3 ml/datasets.py summary name=path ...` to print counts per head.
"""

from __future__ import annotations

import csv
import hashlib
import json
import random
import sys
from collections import Counter
from dataclasses import dataclass, field
from pathlib import Path

from labels import (
    FRICTION,
    HEAD_CLASSES,
    HEAD_NAMES,
    MASK,
    MATERIAL,
    UNEVEN,
    parse_folder,
    parse_head_label,
)

IMAGE_SUFFIXES = {".jpg", ".jpeg", ".png"}
# The phone crops the lower center of the frame: x 25-75 percent, bottom 45 percent.
DASH_CROP = (0.25, 0.55, 0.75, 1.0)


@dataclass(frozen=True)
class Sample:
    path: str
    target: tuple[int, int, int]
    dataset: str
    stratum: str = ""
    group: str = ""
    crop: tuple[float, float, float, float] | None = None
    meta: dict = field(default_factory=dict, compare=False, hash=False)


def index_rscd(root: Path) -> list[Sample]:
    samples: list[Sample] = []
    for folder in sorted(p for p in root.iterdir() if p.is_dir()):
        target = parse_folder(folder.name)
        if target is None:
            continue
        for image in sorted(folder.rglob("*")):
            if image.suffix.lower() in IMAGE_SUFFIXES:
                samples.append(Sample(str(image), target, "rscd", stratum=folder.name))
    return samples


RTK_ASPHALT, RTK_PAVED, RTK_UNPAVED = 1, 2, 3
RTK_MIN_ROAD_FRACTION = 0.15
RTK_BLOCK = 50


def index_rtk(root: Path) -> list[Sample]:
    """RTK frames. root holds image/ and label/ (the unzipped RTK.zip, folder RTK).

    The label is the majority surface class among road-surface pixels inside the
    phone's lower-center crop, kept only when those pixels cover at least 15
    percent of the crop. Frames are numbered in drive order, so groups are blocks
    of 50 consecutive frame numbers; holding out whole blocks limits leakage
    between neighboring frames.
    """
    import numpy as np
    from PIL import Image

    if (root / "RTK").is_dir():
        root = root / "RTK"
    samples: list[Sample] = []
    for image in sorted((root / "image").glob("*.png")):
        label_path = root / "label" / image.name
        if not label_path.exists():
            continue
        mask = np.array(Image.open(label_path))
        if mask.ndim == 3:
            mask = mask[..., 0]
        height, width = mask.shape
        left, top, right, bottom = DASH_CROP
        crop = mask[int(top * height) : int(bottom * height), int(left * width) : int(right * width)]
        counts = [int((crop == code).sum()) for code in (RTK_ASPHALT, RTK_PAVED, RTK_UNPAVED)]
        if sum(counts) < RTK_MIN_ROAD_FRACTION * crop.size:
            continue
        unpaved = counts[2] > counts[0] + counts[1]
        material = MATERIAL.index("unpaved" if unpaved else "paved")
        number = int(image.stem) if image.stem.isdigit() else 0
        samples.append(
            Sample(
                str(image),
                (material, MASK, MASK),
                "rtk",
                stratum="unpaved" if unpaved else "paved",
                group=f"rtk-block-{number // RTK_BLOCK}",
                crop=DASH_CROP,
            )
        )
    return samples


MANIFEST_CORE = ("image", "material", "friction", "uneven", "group", "crop", "source")


def index_manifest(root: Path) -> list[Sample]:
    """root is a labels.csv, or a folder holding labels.csv. Image paths are
    relative to the CSV's folder unless absolute.

    Columns: image, material, friction, uneven (class word or unknown), plus
    optional source (the dataset name used for per-dataset reports and balanced
    sampling; default "manifest"), group, crop (dash or none; dash is the default because the labeling
    tool extracts full frames), and any other columns (lighting, weather, camera,
    road, video, t_sec, lat, lon, or your own), which become per-condition
    columns for ml/eval_arkansas.py --conditions.
    """
    csv_path = root / "labels.csv" if root.is_dir() else root
    base = csv_path.parent
    samples: list[Sample] = []
    with csv_path.open(newline="") as handle:
        for row in csv.DictReader(handle):
            image = Path(row["image"])
            if not image.is_absolute():
                image = base / image
            target = tuple(parse_head_label(i, row.get(HEAD_NAMES[i])) for i in range(3))
            if all(value == MASK for value in target):
                continue
            crop = None if (row.get("crop") or "dash").strip().lower() == "none" else DASH_CROP
            meta = {key: value for key, value in row.items() if key not in MANIFEST_CORE and value not in (None, "")}
            group = (row.get("group") or row.get("video") or "").strip()
            samples.append(Sample(str(image), target, (row.get("source") or "").strip() or "manifest", group=group, crop=crop, meta=meta))
    return samples


ADAPTERS = {"rscd": index_rscd, "rtk": index_rtk, "manifest": index_manifest}


def parse_spec(spec: str) -> tuple[str, Path]:
    name, _, path = spec.partition("=")
    if name not in ADAPTERS or not path:
        raise SystemExit(f"Dataset spec must be name=path with name in {sorted(ADAPTERS)}: {spec!r}")
    return name, Path(path).expanduser()


def load_datasets(specs: list[str], limit_per_dataset: int | None = None, seed: int = 17) -> list[Sample]:
    samples: list[Sample] = []
    for spec in specs:
        name, path = parse_spec(spec)
        rows = ADAPTERS[name](path)
        if limit_per_dataset is not None and len(rows) > limit_per_dataset:
            rows = random.Random(seed).sample(rows, limit_per_dataset)
        samples.extend(rows)
    return samples


def _bucket(text: str, seed: int) -> float:
    digest = hashlib.sha256(f"{seed}:{text}".encode()).digest()
    return int.from_bytes(digest[:8], "big") / 2**64


def split_samples(samples: list[Sample], val_fraction: float = 0.1, seed: int = 17):
    """Train and validation cut.

    A sample with a group is held out with its whole group (hash of the group
    name), so neighboring frames never straddle the cut. A sample without a
    group (RSCD) is cut at random inside its stratum, which can leak between
    neighboring frames; that is the same behavior train_surface.py always had.
    """
    train: list[Sample] = []
    val: list[Sample] = []
    loose: dict[tuple[str, str], list[Sample]] = {}
    for sample in samples:
        if sample.group:
            key = f"{sample.dataset}:{sample.group}"
            (val if _bucket(key, seed) < val_fraction else train).append(sample)
        else:
            loose.setdefault((sample.dataset, sample.stratum), []).append(sample)
    rng = random.Random(seed)
    for key in sorted(loose):
        rows = loose[key]
        rng.shuffle(rows)
        cut = max(1, round(len(rows) * val_fraction)) if len(rows) > 1 and val_fraction > 0 else 0
        val.extend(rows[:cut])
        train.extend(rows[cut:])
    return train, val


def head_counts(samples: list[Sample]) -> dict:
    report = {}
    for head, classes in enumerate(HEAD_CLASSES):
        counts = Counter(sample.target[head] for sample in samples)
        report[HEAD_NAMES[head]] = {
            "labeled": sum(v for k, v in counts.items() if k >= 0),
            "masked": counts.get(MASK, 0),
            **{name: counts.get(i, 0) for i, name in enumerate(classes)},
        }
    return report


def export_manifest(samples: list[Sample], out: Path) -> None:
    """Write samples as a labels.csv. Used to test the evaluation path on a public set."""
    from labels import label_word

    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("w", newline="") as handle:
        writer = csv.writer(handle)
        writer.writerow(["image", "material", "friction", "uneven", "group", "crop", "source"])
        for sample in samples:
            writer.writerow([
                str(Path(sample.path).resolve()),
                *[label_word(i, sample.target[i]) for i in range(3)],
                sample.group,
                "dash" if sample.crop else "none",
                sample.dataset,
            ])


def main(argv: list[str]) -> int:
    if len(argv) >= 5 and argv[1] == "export":
        # export OUT.csv train|val|all[:VAL_FRACTION] spec...   (the split train_multi.py makes)
        which, _, fraction = argv[3].partition(":")
        rows = load_datasets(argv[4:])
        train, val = split_samples(rows, float(fraction or 0.1))
        export_manifest({"train": train, "val": val, "all": rows}[which], Path(argv[2]))
        print(f"Wrote {argv[2]}")
        return 0
    if len(argv) < 3 or argv[1] != "summary":
        print("usage: python3 ml/datasets.py summary rscd=PATH [rtk=PATH] [manifest=CSV]\n"
              "       python3 ml/datasets.py export OUT.csv val:0.25 rtk=PATH", file=sys.stderr)
        return 2
    samples = load_datasets(argv[2:])
    by_dataset = {name: [s for s in samples if s.dataset == name] for name in sorted({s.dataset for s in samples})}
    print(json.dumps({name: {"images": len(rows), "heads": head_counts(rows)} for name, rows in by_dataset.items()}, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
