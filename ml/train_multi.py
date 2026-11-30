#!/usr/bin/env python3
"""Train the three-head RoadNet on one or more datasets, with augmentation.

This is train_surface.py generalized: datasets come from the registry in
ml/datasets.py, each dataset labels only the heads it can (the rest are masked
in the loss), and training images can pass through ml/augment.py. The
checkpoint format is the same, so ml/convert_coreml.py and ml/eval_*.py read it.

Mac (Apple silicon) example, after the setup in ml/README.md:

    python3 ml/train_multi.py --dataset rscd=ml/data/rscd --dataset rtk=ml/data/rtk \
        --aug strong --epochs 6 --device mps --out ml/runs/multi.pt

--eval-dataset NAME=PATH scores a dataset the model never trains on, every
epoch. That is a zero-shot cross-dataset check, not a model-selection signal.
Validation is cut by group when a dataset has groups (RTK frame blocks, labeled
video), and at random inside a class folder when it does not (RSCD, which can
leak between neighboring frames). Neither is an Arkansas result.
"""

from __future__ import annotations

import argparse
import functools
import json
import platform
import random
import sys
import time
from pathlib import Path

import augment
import datasets
from labels import FRICTION, HEAD_CLASSES, HEAD_NAMES, MASK, MATERIAL, UNEVEN
from metrics import head_report


def pick_device(name: str):
    import torch

    if name != "auto":
        return torch.device(name)
    if torch.cuda.is_available():
        return torch.device("cuda")
    if getattr(torch.backends, "mps", None) and torch.backends.mps.is_available():
        return torch.device("mps")
    return torch.device("cpu")


def class_weights(samples, head: int, n_classes: int):
    import torch

    counts = [0] * n_classes
    for sample in samples:
        if sample.target[head] >= 0:
            counts[sample.target[head]] += 1
    total, present = sum(counts), sum(1 for c in counts if c)
    return torch.tensor([0.0 if c == 0 else total / (present * c) for c in counts], dtype=torch.float)


@functools.cache
def build_dataset_class():
    import torch
    from PIL import Image
    from torch.utils.data import Dataset
    from roadnet import IMAGENET_MEAN, IMAGENET_STD

    mean = torch.tensor(IMAGENET_MEAN).view(3, 1, 1)
    std = torch.tensor(IMAGENET_STD).view(3, 1, 1)

    class Roads(Dataset):
        def __init__(self, items, size: int, aug_config: dict | None):
            self.items, self.size, self.aug_config = items, size, aug_config

        def __len__(self):
            return len(self.items)

        def __getitem__(self, index):
            sample = self.items[index]
            image = Image.open(sample.path).convert("RGB")
            if sample.crop is not None:
                w, h = image.size
                left, top, right, bottom = sample.crop
                image = image.crop((int(left * w), int(top * h), int(right * w), int(bottom * h)))
            image = image.resize((self.size, self.size), Image.BILINEAR)
            if self.aug_config:
                image = augment.apply(image, self.aug_config, random.Random())
            import numpy as np

            tensor = torch.from_numpy(np.asarray(image, dtype=np.float32) / 255.0).permute(2, 0, 1)
            return (tensor - mean) / std, torch.tensor(sample.target, dtype=torch.long), index

    # macOS starts DataLoader workers with spawn, which pickles the dataset by class name, so the class must be
    # reachable as an attribute of this module (see __getattr__ below). functools.cache keeps it one object.
    Roads.__module__ = __name__
    Roads.__qualname__ = "Roads"
    return Roads


def __getattr__(name: str):
    if name == "Roads":
        return build_dataset_class()
    raise AttributeError(name)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--dataset", action="append", default=[], help="name=path, repeatable (rscd, rtk, manifest)")
    parser.add_argument("--eval-dataset", action="append", default=[], help="name=path, never trained on")
    parser.add_argument("--val-dataset", action="append", default=[], help="name=path validation sets for checkpoint selection; when given, --dataset is used whole and nothing is split")
    parser.add_argument("--limit-per-dataset", type=int, default=None, help="random subset size per dataset")
    parser.add_argument("--val-fraction", type=float, default=0.1)
    parser.add_argument("--epochs", type=int, default=5)
    parser.add_argument("--batch", type=int, default=32)
    parser.add_argument("--img-size", type=int, default=224)
    parser.add_argument("--lr", type=float, default=1e-3)
    parser.add_argument("--amp", action="store_true", help="fp16 autocast (CUDA only)")
    parser.add_argument("--select", choices=("best", "last"), default="best", help="keep the best validation epoch or the last epoch")
    parser.add_argument("--aug", default="light", help="none, light, strong, or a JSON file (see ml/augment.py)")
    parser.add_argument("--sampler", choices=("natural", "dataset_balanced"), default="natural")
    parser.add_argument("--device", default="auto", help="auto, cpu, mps, cuda")
    parser.add_argument("--workers", type=int, default=2)
    parser.add_argument("--seed", type=int, default=17)
    parser.add_argument("--no-pretrained", action="store_true", help="skip the ImageNet weights (offline tests)")
    parser.add_argument("--out", type=Path, default=Path("ml/runs/multi.pt"))
    args = parser.parse_args()
    if not args.dataset:
        parser.error("at least one --dataset is required")

    try:
        import numpy as np
        import torch
        from torch import nn
        from torch.utils.data import DataLoader, WeightedRandomSampler
        from roadnet import IMAGENET_MEAN, IMAGENET_STD, RoadNet
    except ImportError:
        print("Install the packages in ml/requirements.txt (see ml/README.md).", file=sys.stderr)
        return 1

    random.seed(args.seed)
    torch.manual_seed(args.seed)
    rows = datasets.load_datasets(args.dataset, args.limit_per_dataset, args.seed)
    if args.val_dataset:
        train_rows, val_rows = rows, datasets.load_datasets(args.val_dataset, args.limit_per_dataset, args.seed)
    else:
        train_rows, val_rows = datasets.split_samples(rows, args.val_fraction, args.seed)
    eval_rows = datasets.load_datasets(args.eval_dataset, args.limit_per_dataset, args.seed) if args.eval_dataset else []
    names = sorted({s.dataset for s in rows})
    summary = {
        "datasets": {n: len([s for s in rows if s.dataset == n]) for n in names},
        "train": len(train_rows),
        "validation": len(val_rows),
        "eval_only": {n: len([s for s in eval_rows if s.dataset == n]) for n in sorted({s.dataset for s in eval_rows})},
        "train_heads": datasets.head_counts(train_rows),
    }
    print(json.dumps(summary), flush=True)
    if MATERIAL.index("paved") not in {s.target[0] for s in train_rows}:
        print("Need paved images in the training set.", file=sys.stderr)
        return 1

    device = pick_device(args.device)
    Roads = build_dataset_class()
    aug_config = augment.load_config(args.aug)
    sampler = None
    if args.sampler == "dataset_balanced":
        per = {n: sum(1 for s in train_rows if s.dataset == n) for n in names}
        sampler = WeightedRandomSampler([1.0 / per[s.dataset] for s in train_rows], num_samples=len(train_rows), replacement=True)
    loader_args = dict(batch_size=args.batch, num_workers=args.workers, pin_memory=device.type == "cuda", persistent_workers=args.workers > 0)
    train_loader = DataLoader(Roads(train_rows, args.img_size, aug_config), shuffle=sampler is None, sampler=sampler, **loader_args)
    val_loader = DataLoader(Roads(val_rows, args.img_size, None), **loader_args) if val_rows else None
    eval_loader = DataLoader(Roads(eval_rows, args.img_size, None), **loader_args) if eval_rows else None

    model = RoadNet(pretrained=not args.no_pretrained).to(device)
    optimizer = torch.optim.Adam(model.parameters(), lr=args.lr)
    scheduler = torch.optim.lr_scheduler.CosineAnnealingLR(optimizer, T_max=max(1, args.epochs))
    use_amp = args.amp and device.type == "cuda"
    scaler = torch.amp.GradScaler("cuda", enabled=use_amp)
    losses = [
        nn.CrossEntropyLoss(weight=class_weights(train_rows, i, len(HEAD_CLASSES[i])).to(device), ignore_index=MASK)
        for i in range(3)
    ]

    def masked_loss(logits, target, fn):
        return fn(logits, target) if bool((target >= 0).any()) else logits.sum() * 0

    def evaluate(loader, items) -> dict:
        model.eval()
        probs = [[], [], []]
        targets = []
        order = []
        with torch.no_grad():
            for images, target, index in loader:
                with torch.autocast("cuda", dtype=torch.float16, enabled=use_amp):
                    heads = model(images.to(device))
                for i, logits in enumerate(h.float() for h in heads):
                    probs[i].append(logits.softmax(dim=1).cpu().numpy())
                targets.append(target.numpy())
                order.append(index.numpy())
        if not targets:
            return {}
        targets, order = np.concatenate(targets), np.concatenate(order)
        probs = [np.concatenate(p) for p in probs]
        report = {}
        for scope in ["all", *sorted({items[i].dataset for i in order})]:
            keep = np.array([scope == "all" or items[i].dataset == scope for i in order])
            report[scope] = {
                HEAD_NAMES[h]: {
                    k: v
                    for k, v in head_report(targets[keep][:, h], probs[h][keep], HEAD_CLASSES[h], resamples=0).items()
                    if k in ("n", "accuracy", "macro_f1", "ece")
                }
                for h in range(3)
            }
        return report

    def score(report) -> float:
        accs = [
            head["accuracy"]
            for scope, heads in report.items()
            if scope != "all"
            for head in heads.values()
            if head.get("n")
        ]
        return sum(accs) / len(accs) if accs else -1.0

    history, best, best_state = [], -1.0, None
    started = time.time()
    args.out.parent.mkdir(parents=True, exist_ok=True)
    for epoch in range(args.epochs):
        model.train()
        total, seen = 0.0, 0
        for images, target, _ in train_loader:
            images, target = images.to(device), target.to(device)
            optimizer.zero_grad()
            with torch.autocast("cuda", dtype=torch.float16, enabled=use_amp):
                heads = model(images)
            loss = sum(masked_loss(heads[i].float(), target[:, i], losses[i]) for i in range(3))
            scaler.scale(loss).backward()
            scaler.step(optimizer)
            scaler.update()
            total += float(loss.detach()) * images.size(0)
            seen += images.size(0)
        scheduler.step()
        row = {"epoch": epoch + 1, "loss": total / max(seen, 1), "seconds_elapsed": round(time.time() - started, 1)}
        if val_loader is not None:
            row["validation"] = evaluate(val_loader, val_rows)
            current = score(row["validation"])
            if current > best:
                best, best_state = current, {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
        if eval_loader is not None:
            row["eval_only"] = evaluate(eval_loader, eval_rows)
        history.append(row)
        print(json.dumps(row), flush=True)

    if best_state is not None and args.select == "best":
        model.load_state_dict(best_state)
    torch.save(
        {
            "state_dict": model.state_dict(),
            "material_labels": list(MATERIAL),
            "friction_labels": list(FRICTION),
            "uneven_labels": list(UNEVEN),
            "mean": list(IMAGENET_MEAN),
            "std": list(IMAGENET_STD),
            "datasets": args.dataset,
            "aug": args.aug,
        },
        args.out,
    )
    metrics = {
        **summary,
        "args": {k: (str(v) if isinstance(v, Path) else v) for k, v in vars(args).items()},
        "device": str(device),
        "torch": torch.__version__,
        "platform": platform.platform(),
        "epochs": history,
        "train_seconds": round(time.time() - started, 1),
        "note": "Validation is for checkpoint selection only. Do not quote it as a road-test result.",
    }
    args.out.with_suffix(".metrics.json").write_text(json.dumps(metrics, indent=2) + "\n")
    print(f"Wrote {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
