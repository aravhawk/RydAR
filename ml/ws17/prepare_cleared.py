#!/usr/bin/env python3
"""Build manifests for the datasets whose publishers' own pages allow commercial reuse (see
docs/results/ws17-datasets.md). Nothing here touches RSCD.

    python3 ml/ws17/prepare_cleared.py --work /kaggle/temp/rydar --kaggle-input /kaggle/input

Sources
  rtkq     Road Traversing Knowledge, Quality Classification, Mendeley ffwgjdfn86, CC BY 4.0.
           6,297 Brazilian webcam frames: surface (asphalt, paved, unpaved) by quality (good, regular, bad).
           material = surface. uneven is a PROXY: good->smooth, regular->slight, bad->severe.
  seasons  Dataset of Unpaved and Paved Road Surface with Seasons, Mendeley tj2m7zz4rg, CC BY 4.0.
           Only the 'Final' 512x512 images (4,242). material = Paved Road / Unpaved Road folder. The rainy-season
           folder is NOT labeled wet, so friction stays masked; the season is a slice column only.
  cycling  Gravel Roads of Loudoun County Virginia, Kaggle goldfinch/cycling-images, MIT. GoPro stills,
           gravel and pavement folders. material only.
  wadverse Weather Adverse Road Defect, Kaggle lauraparejaprieto/weather-adverse-road-defect-semantic-segmentation,
           Apache 2.0. 335 GoPro frames labeled dry, wet or half. friction = dry or wet; half is masked.

Every dataset is cut into train / val / test by whole blocks of consecutive frames (or by sequence), never by
random frame, and the RTK-quality blocks reuse the RTK held-out rule so the two sets of the same lab never
share a block across train and test. Writes <work>/manifests/<name>_{train,val,test}.csv.
"""

from __future__ import annotations

import argparse
import csv
import json
import os
import re
import sys
import zipfile
from pathlib import Path

ML = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ML))
sys.path.insert(0, str(ML / "kaggle"))

import prepare_data  # noqa: E402
from datasets import RTK_BLOCK, _bucket  # noqa: E402

RTKQ_URL = "https://data.mendeley.com/public-files/datasets/ffwgjdfn86/files/544006e3-1f21-47b3-944b-33316ff72d34/file_downloaded"
RTKQ_BYTES = 208_748_027
RTKQ_SHA256 = "878eb475d2913f65068e95cd124549ee2ba35e12788d166ce899a3bd0a11cc97"
SEASONS_URL = "https://data.mendeley.com/public-files/datasets/tj2m7zz4rg/files/cd82ea85-589f-465f-b032-1c85cd76ef54/file_downloaded"
SEASONS_BYTES = 5_447_475_954
SEASONS_SHA256 = "939638e2fb780bb02610777345034cb40edcd0b80f41c0a1973afcf9099d52c5"
COLUMNS = ["image", "material", "friction", "uneven", "group", "crop", "source", "folder", "day", "clock_period", "split", "season", "quality", "surface"]
QUALITY_TO_UNEVEN = {"good": "smooth", "regular": "slight", "bad": "severe"}


def row(**values) -> dict:
    base = {c: "" for c in COLUMNS}
    base.update({"friction": "unknown", "uneven": "unknown", "material": "unknown", "crop": "dash"})
    base.update(values)
    return base


def split_of(source: str, group: str) -> str:
    """test 20%, val 10%, train 70%, by group hash. RTK-quality blocks use the RTK rule so they match."""
    if source == "rtkq":
        # RTK held out 25% of 50-frame blocks (datasets.split_samples with 0.25). Reuse that exact bucket.
        key = f"rtk:{group}"
        if _bucket(key, 17) < 0.25:
            return "test"
        return "val" if _bucket(key, 18) < 0.12 else "train"
    value = _bucket(f"{source}:{group}", 17)
    return "test" if value < 0.2 else ("val" if value < 0.3 else "train")


def rtkq(work: Path) -> list[dict]:
    zip_path = work / "RTKQ.zip"
    prepare_data.download(RTKQ_URL, zip_path, RTKQ_BYTES)
    if prepare_data.sha256(zip_path) != RTKQ_SHA256:
        raise SystemExit("RTKQ.zip hash changed")
    out = work / "rtkq"
    if not out.exists():
        zipfile.ZipFile(zip_path).extractall(out)
    rows = []
    for image in sorted(out.rglob("*.jpg")):
        surface, _, quality = image.parent.name.partition("_")
        number = int(image.stem) if image.stem.isdigit() else 0
        group = f"rtk-block-{number // RTK_BLOCK}"
        rows.append(row(
            image=str(image), material="unpaved" if surface == "unpaved" else "paved", uneven=QUALITY_TO_UNEVEN[quality],
            group=group, source="rtkq", folder=image.parent.name, surface=surface, quality=quality,
        ))
    return rows


def seasons(work: Path) -> list[dict]:
    zip_path = work / "SEASONS.zip"
    prepare_data.download(SEASONS_URL, zip_path, SEASONS_BYTES)
    if prepare_data.sha256(zip_path) != SEASONS_SHA256:
        raise SystemExit("SEASONS.zip hash changed")
    out = work / "seasons"
    rows = []
    with zipfile.ZipFile(zip_path) as zf:
        for info in zf.infolist():
            name = info.filename
            if info.is_dir() or "/Road Surface Image/" not in name or "/Final/" not in name or not name.lower().endswith((".jpg", ".jpeg", ".png")):
                continue
            dest = out / name.replace("/", "__")
            if not dest.exists():
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(zf.read(info))
            parts = name.split("/")
            paved = "Paved Road" in parts
            kind = parts[parts.index("Final") - 1]
            season = "rainy" if "ain" in kind else "summer"
            match = re.search(r"\((\d+)\)", parts[-1])
            number = int(match.group(1)) if match else 0
            rows.append(row(
                image=str(dest), material="paved" if paved else "unpaved", group=f"seasons-{'p' if paved else 'u'}-{season}-{number // 25}",
                crop="none", source="seasons", folder="/".join(parts[2:-2]), season=season, surface="paved" if paved else "unpaved",
            ))
    return rows


def locate(base: Path, handle: str, marker: str) -> Path | None:
    slug = handle.split("/")[1]
    for candidate in (base / slug, *base.glob(f"*/{slug}"), *base.glob(f"*/*/{slug}")):
        if (candidate / marker).exists():
            return candidate
    try:
        os.environ.pop("KAGGLE_KERNEL_RUN_TYPE", None)
        import kagglehub
        candidate = Path(kagglehub.dataset_download(handle))
    except Exception as error:
        print(f"dataset {handle} is not attached and the download failed: {error}", flush=True)
        return None
    return candidate if (candidate / marker).exists() else None


def cycling(root: Path | None) -> list[dict]:
    rows = []
    if root is None:
        return rows
    for folder, material in (("gravel", "unpaved"), ("pavement", "paved")):
        for image in sorted((root / folder).glob("*.jpg")):
            number = int(re.match(r"(\d+)", image.stem).group(1))
            rows.append(row(image=str(image), material=material, group=f"cycling-{folder}-{number // 30}", source="cycling", folder=folder, surface=material))
    return rows


def wadverse(root: Path | None) -> list[dict]:
    rows = []
    if root is None:
        return rows
    base = root / "final_dataset"
    with (base / "metadata.csv").open(newline="") as handle:
        for meta in csv.DictReader(handle):
            friction = {"dry": "dry", "wet": "wet"}.get(meta["condition"], "unknown")
            sequence = meta["filename"].split("_")[0]
            rows.append(row(image=str(base / "images" / meta["filename"]), friction=friction, group=f"wadverse-{sequence}", source="wadverse", folder=meta["condition"]))
    return rows


def write(path: Path, rows: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=COLUMNS)
        writer.writeheader()
        writer.writerows(rows)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--work", type=Path, required=True)
    parser.add_argument("--kaggle-input", type=Path, default=Path("/kaggle/input"))
    parser.add_argument("--skip", default="", help="comma list of sources to skip")
    args = parser.parse_args()
    skip = set(filter(None, args.skip.split(",")))
    sources = {
        "rtkq": lambda: rtkq(args.work),
        "seasons": lambda: seasons(args.work),
        "cycling": lambda: cycling(locate(args.kaggle_input, "goldfinch/cycling-images", "gravel")),
        "wadverse": lambda: wadverse(locate(args.kaggle_input, "lauraparejaprieto/weather-adverse-road-defect-semantic-segmentation", "final_dataset")),
    }
    report = {}
    for name, build in sources.items():
        if name in skip:
            continue
        rows = build()
        for r in rows:
            r["split"] = split_of(name, r["group"])
        report[name] = {"images": len(rows)}
        write(args.work / "manifests" / f"{name}_all.csv", rows)
        for side in ("train", "val", "test"):
            part = [r for r in rows if r["split"] == side]
            write(args.work / "manifests" / f"{name}_{side}.csv", part)
            report[name][side] = {"images": len(part), "groups": len({r["group"] for r in part}), "material": {k: sum(r["material"] == k for r in part) for k in ("paved", "unpaved")}, "friction": {k: sum(r["friction"] == k for r in part) for k in ("dry", "wet")}, "uneven": {k: sum(r["uneven"] == k for r in part) for k in ("smooth", "slight", "severe")}}
        print(name, json.dumps(report[name]), flush=True)
    (args.work / "cleared_report.json").write_text(json.dumps(report, indent=1) + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
