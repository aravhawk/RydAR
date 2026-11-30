#!/usr/bin/env python3
"""Download RSCD and RTK and build the day-held-out manifests for the Kaggle run.

    python3 ml/kaggle/prepare_data.py --work /kaggle/temp/rydar

Writes, under <work>/manifests (columns: image, material, friction, uneven, group,
crop, source, plus condition columns):
  rscd_train.csv     capped sample of RSCD train-set images from TRAIN days
  rscd_val.csv       capped sample from VALIDATION days (checkpoint selection only)
  rscd_test_days.csv capped sample from TEST days (never trained on or used to pick a checkpoint)
  rscd_testseq.csv   the 12 official RSCD test-set sequences, 8 labeled patches per frame
                     (June to July 2022, all later than every training day)
  rtk_train.csv, rtk_heldout.csv, rtk_all.csv   RTK (Brazil), heldout = whole 50-frame blocks
and <work>/data_report.json with every count, the day assignment, and the download checks.

Sources (Mendeley lists both as CC BY 4.0, but the RSCD authors' own site says CC BY-NC;
see docs/results/surface-dataset-licenses.md, which treats RSCD as research-only):
  RSCD  https://data.mendeley.com/datasets/w86hvkrzc5  (6,043,496,636 bytes)
  RTK   https://data.mendeley.com/datasets/hssswvmjwf  (sha256 pinned below)
"""

from __future__ import annotations

import argparse
import collections
import csv
import hashlib
import json
import random
import shutil
import subprocess
import sys
import threading
import time
import zipfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ML = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ML))

import datasets  # noqa: E402
import rscd_split  # noqa: E402
from eval_sequences import CROP_H, CROP_W, PATCHES, labels_for  # noqa: E402
from labels import label_word, parse_folder  # noqa: E402

RSCD_URL = (
    "https://data.mendeley.com/public-files/datasets/w86hvkrzc5/files/"
    "ece1801c-6c4c-4150-b7da-9bc78270b3bd/file_downloaded"
)
RSCD_BYTES = 6_043_496_636
RTK_URL = (
    "https://data.mendeley.com/public-files/datasets/hssswvmjwf/files/"
    "2c72e75d-1f50-457a-86f0-a5e3a4174df9/file_downloaded"
)
RTK_BYTES = 101_609_702
RTK_SHA256 = "78803e8df89eae6130139ee9c48de947edd08015fe56826c30fdacb2599841db"
COLUMNS = ["image", "material", "friction", "uneven", "group", "crop", "source", "folder", "day", "clock_period", "split"]


CHUNK = 256 * 1024 * 1024


def download(url: str, dest: Path, total: int) -> None:
    """Fetch url in 256 MB byte ranges. Mendeley answers a request without a Range
    header with a 395-byte JSON error instead of the file, so ranges are required."""
    if dest.exists():
        return
    dest.parent.mkdir(parents=True, exist_ok=True)
    partial = dest.with_suffix(dest.suffix + ".part")
    started = time.time()
    print(f"downloading {url} to {dest}", flush=True)
    with partial.open("wb") as out:
        for start in range(0, total, CHUNK):
            end = min(start + CHUNK, total) - 1
            piece = partial.with_suffix(".chunk")
            for attempt in range(12):
                subprocess.run(["curl", "-sSL", "-A", "Mozilla/5.0", "--max-time", "900", "-r", f"{start}-{end}", "-o", str(piece), url], check=True)
                if piece.stat().st_size == end - start + 1:
                    break
                time.sleep(min(60, 10 * (attempt + 1)))
            else:
                raise SystemExit(f"range {start}-{end} came back as {piece.stat().st_size} bytes")
            with piece.open("rb") as handle:
                shutil.copyfileobj(handle, out)
            print(f"  {end + 1}/{total} bytes, {time.time() - started:.0f}s", flush=True)
    partial.rename(dest)
    print(f"downloaded {dest.stat().st_size} bytes in {time.time() - started:.0f}s", flush=True)


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def write_manifest(path: Path, rows: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=COLUMNS)
        writer.writeheader()
        writer.writerows(rows)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--work", type=Path, required=True)
    parser.add_argument("--train-cap", type=int, default=3500, help="max images per class in train")
    parser.add_argument("--val-cap", type=int, default=300)
    parser.add_argument("--test-cap", type=int, default=500)
    parser.add_argument("--seed", type=int, default=17)
    parser.add_argument("--workers", type=int, default=8)
    args = parser.parse_args()
    work = args.work
    report: dict = {"seed": args.seed, "caps": {"train": args.train_cap, "val": args.val_cap, "test": args.test_cap}}

    rscd_zip = work / "RSCD.zip"
    download(RSCD_URL, rscd_zip, RSCD_BYTES)
    report["rscd_zip_bytes"] = rscd_zip.stat().st_size
    if rscd_zip.stat().st_size != RSCD_BYTES:
        raise SystemExit(f"RSCD.zip is {rscd_zip.stat().st_size} bytes, expected {RSCD_BYTES}")
    zf = zipfile.ZipFile(rscd_zip)
    print("zip opened", flush=True)

    by_class: dict[str, list[tuple[str, int | None, zipfile.ZipInfo]]] = collections.defaultdict(list)
    sequences: dict[str, list[zipfile.ZipInfo]] = collections.defaultdict(list)
    for info in zf.infolist():
        if info.is_dir():
            continue
        parts = info.filename.split("/")
        if len(parts) == 4 and parts[1] == "train-set" and parse_folder(parts[2]) is not None:
            day, hour = rscd_split.parse_name(parts[3])
            by_class[parts[2]].append((day, hour, info))
        elif len(parts) == 4 and parts[1] == "test-set" and parts[3].endswith(".jpg"):
            sequences[parts[2]].append(info)
    print("members indexed", flush=True)
    class_days = {c: collections.Counter(d for d, _, _ in rows) for c, rows in by_class.items()}
    assignment, split_seed = rscd_split.assign_days(class_days)
    print("day split seed", split_seed, flush=True)
    report["rscd_train_members"] = sum(len(v) for v in by_class.values())
    report["day_split_seed"] = split_seed
    report["days"] = {side: sorted(d for d, s in assignment.items() if s == side) for side in ("train", "val", "test")}
    report["images_by_split_full"] = {
        side: sum(c for counts in class_days.values() for d, c in counts.items() if assignment[d] == side)
        for side in ("train", "val", "test")
    }

    rng = random.Random(args.seed)
    chosen: dict[str, list] = {"train": [], "val": [], "test": []}
    caps = {"train": args.train_cap, "val": args.val_cap, "test": args.test_cap}
    for cls in sorted(by_class):
        for side in chosen:
            members = sorted((m for m in by_class[cls] if assignment[m[0]] == side), key=lambda m: m[2].filename)
            rng.shuffle(members)
            chosen[side].extend((cls, *m) for m in members[: caps[side]])

    local = threading.local()

    def open_zip() -> zipfile.ZipFile:
        if not hasattr(local, "zf"):
            local.zf = zipfile.ZipFile(rscd_zip)
        return local.zf

    def extract(job):
        side, cls, day, hour, info = job
        dest = work / "rscd" / side / cls / Path(info.filename).name
        if not dest.exists():
            dest.parent.mkdir(parents=True, exist_ok=True)
            with open_zip().open(info) as src, dest.open("wb") as out:
                shutil.copyfileobj(src, out)
        target = parse_folder(cls)
        return {
            "image": str(dest), "material": label_word(0, target[0]), "friction": label_word(1, target[1]),
            "uneven": label_word(2, target[2]), "group": day, "crop": "none", "source": "rscd",
            "folder": cls, "day": day, "clock_period": rscd_split.clock_period(hour), "split": side,
        }

    manifests = work / "manifests"
    with ThreadPoolExecutor(args.workers) as pool:
        for side, name in (("train", "rscd_train"), ("val", "rscd_val"), ("test", "rscd_test_days")):
            rows = list(pool.map(extract, [(side, *job) for job in chosen[side]]))
            write_manifest(manifests / f"{name}.csv", rows)
            report[name] = {
                "images": len(rows),
                "days": len({r["day"] for r in rows}),
                "classes": len({r["folder"] for r in rows}),
                "heads": datasets.head_counts(datasets.index_manifest(manifests / f"{name}.csv")),
            }
            print(name, len(rows), flush=True)

    from PIL import Image

    seq_rows = []
    for seq in sorted(sequences, key=int):
        for info in sorted(sequences[seq], key=lambda i: i.filename):
            stem = info.filename[: -len(".jpg")]
            targets = labels_for(zf.read(stem + ".txt").decode())
            name = Path(info.filename).name
            date, hour = name[:10], int(name[11:13])
            with zf.open(info) as handle:
                frame = Image.open(handle).convert("RGB")
            for k, ((x, y), target) in enumerate(zip(PATCHES, targets)):
                dest = work / "rscd_testseq" / seq / f"{Path(name).stem}_{k}.jpg"
                dest.parent.mkdir(parents=True, exist_ok=True)
                frame.crop((x, y, x + CROP_W, y + CROP_H)).save(dest, quality=95)
                seq_rows.append({
                    "image": str(dest), "material": label_word(0, target[0]), "friction": label_word(1, target[1]),
                    "uneven": label_word(2, target[2]), "group": f"seq{seq}-{date}", "crop": "none", "source": "rscd_testseq",
                    "folder": "", "day": date.replace("-", ""), "clock_period": rscd_split.clock_period(hour), "split": "testseq",
                })
    write_manifest(manifests / "rscd_testseq.csv", seq_rows)
    report["rscd_testseq"] = {
        "patches": len(seq_rows),
        "sequences": len(sequences),
        "dates": sorted({r["day"] for r in seq_rows}),
        "later_than_all_train_days": min(r["day"] for r in seq_rows) > max(report["days"]["train"] + report["days"]["val"] + report["days"]["test"]),
        "heads": datasets.head_counts(datasets.index_manifest(manifests / "rscd_testseq.csv")),
    }
    print("rscd_testseq", len(seq_rows), flush=True)

    rtk_zip = work / "RTK.zip"
    download(RTK_URL, rtk_zip, RTK_BYTES)
    report["rtk_zip_sha256"] = sha256(rtk_zip)
    if report["rtk_zip_sha256"] != RTK_SHA256:
        raise SystemExit("RTK.zip hash changed")
    if not (work / "rtk" / "RTK").is_dir():
        zipfile.ZipFile(rtk_zip).extractall(work / "rtk")
    rtk = datasets.index_rtk(work / "rtk")
    train, heldout = datasets.split_samples(rtk, 0.25, args.seed)
    for name, rows in (("rtk_all", rtk), ("rtk_train", train), ("rtk_heldout", heldout)):
        datasets.export_manifest(rows, manifests / f"{name}.csv")
        report[name] = {"images": len(rows), "groups": len({s.group for s in rows}), "heads": datasets.head_counts(rows)}
    (work / "data_report.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps({k: v for k, v in report.items() if k not in ("days",)}, indent=1)[:3000])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
