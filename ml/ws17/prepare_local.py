#!/usr/bin/env python3
"""Build the two test manifests that fit on a laptop-class machine: the 12 official RSCD test
sequences (321 MB range download, research-only data) and the whole RTK set (CC BY 4.0).

    python3 ml/ws17/prepare_local.py --work ~/.capy/work/ws17/data --rtk ml/data/rtk

Writes <work>/manifests/rscd_testseq.csv and rtk_all.csv with the same columns as
ml/kaggle/prepare_data.py, so the error analysis scripts read local and Kaggle manifests alike.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

ML = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ML))
sys.path.insert(0, str(ML / "kaggle"))

import datasets  # noqa: E402
import eval_sequences as seq  # noqa: E402
import prepare_data  # noqa: E402
import rscd_split  # noqa: E402
from labels import label_word  # noqa: E402


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--work", type=Path, required=True)
    parser.add_argument("--rtk", type=Path, required=True, help="folder that holds RTK/ (unzipped RTK.zip)")
    args = parser.parse_args()
    work = args.work
    manifests = work / "manifests"

    prefix = work / "rscd_prefix.zip"
    seq.download_prefix(prefix)
    test_dir = work / "rscd_test_raw"
    if not test_dir.exists():
        count = seq.extract_test_set(prefix.read_bytes(), test_dir)
        print("test-set members extracted:", count, flush=True)

    from PIL import Image

    rows = []
    for seq_dir in sorted((p for p in test_dir.iterdir() if p.is_dir()), key=lambda p: int(p.name)):
        for frame in sorted(seq_dir.glob("*.jpg")):
            targets = seq.labels_for(frame.with_suffix(".txt").read_text())
            name = frame.name
            date, hour = name[:10], int(name[11:13])
            image = Image.open(frame).convert("RGB")
            for k, ((x, y), target) in enumerate(zip(seq.PATCHES, targets)):
                dest = work / "rscd_testseq" / seq_dir.name / f"{frame.stem}_{k}.jpg"
                dest.parent.mkdir(parents=True, exist_ok=True)
                if not dest.exists():
                    image.crop((x, y, x + seq.CROP_W, y + seq.CROP_H)).save(dest, quality=95)
                rows.append({
                    "image": str(dest), "material": label_word(0, target[0]), "friction": label_word(1, target[1]),
                    "uneven": label_word(2, target[2]), "group": f"seq{seq_dir.name}-{date}", "crop": "none",
                    "source": "rscd_testseq", "folder": "", "day": date.replace("-", ""),
                    "clock_period": rscd_split.clock_period(hour), "split": "testseq",
                })
    prepare_data.write_manifest(manifests / "rscd_testseq.csv", rows)
    print("rscd_testseq patches:", len(rows), flush=True)

    rtk = datasets.index_rtk(args.rtk)
    datasets.export_manifest(rtk, manifests / "rtk_all.csv")
    print("rtk_all images:", len(rtk), flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
