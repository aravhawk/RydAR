#!/usr/bin/env python3
"""Three-head road-surface trainer built for a Kaggle T4: uint8 caches, GPU augmentation, EMA, label smoothing,
per-head temperature scaling, optional knowledge distillation, optional fine-tuning from a checkpoint.

    python3 ml/ws17/fast_train.py --train rscd=cache/rscd_train --val cache/rscd_val \
        --eval rscd_testseq=cache/rscd_testseq --eval rtk_all=cache/rtk_all \
        --backbone mobilenetv4_conv_small.e2400_r224_in1k --epochs 20 --aug strong2 --out runs/r1

Caches come from ml/ws17/cache.py. A dataset that does not label a head contributes nothing to that head's
loss (the target is -1), exactly as ml/train_multi.py does. Writes <out>.pt (the checkpoint, EMA weights, with the
fitted temperatures), <out>.metrics.json, and <out>.<eval name>.csv, one labeled prediction file per --eval set
that ml/ws17/analyze.py and ml/ws17/slices.py read.
"""

from __future__ import annotations

import argparse
import copy
import csv
import json
import queue
import sys
import threading
import time
from pathlib import Path

ML = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ML))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import numpy as np  # noqa: E402
import torch  # noqa: E402
import torch.nn.functional as F  # noqa: E402

import gpu_aug  # noqa: E402
from labels import FRICTION, MATERIAL, UNEVEN, parse_head_label  # noqa: E402
from metrics import ece  # noqa: E402
from roadnet import BACKBONE, IMAGENET_MEAN, IMAGENET_STD, RoadNet  # noqa: E402

HEADS = ("material", "friction", "uneven")
CLASSES = (MATERIAL, FRICTION, UNEVEN)
TRAINED = (2, 4, 3)


class Cache:
    def __init__(self, name: str, prefix: str, in_ram: bool = True) -> None:
        self.name = name
        path = prefix + ".u8.npy"
        mapped = np.load(path, mmap_mode="r")
        self.pixels = np.ascontiguousarray(mapped) if in_ram else mapped
        self.rows = json.loads(Path(prefix + ".json").read_text())
        self.targets = np.array([[parse_head_label(h, r.get(HEADS[h])) for h in range(3)] for r in self.rows], dtype=np.int64)
        self.n = len(self.rows)


def to_batch(arrays: list[np.ndarray], device) -> torch.Tensor:
    batch = torch.from_numpy(np.stack(arrays)).to(device, non_blocking=True)
    return batch.permute(0, 3, 1, 2).float().div_(255.0)


def logits_for(model, caches: list[Cache], device, batch: int = 256, amp: bool = True):
    model.eval()
    outs: list[list[np.ndarray]] = [[], [], []]
    with torch.no_grad(), torch.autocast(device.type, dtype=torch.float16, enabled=amp and device.type == "cuda"):
        for cache in caches:
            for start in range(0, cache.n, batch):
                x = to_batch(list(cache.pixels[start : start + batch]), device)
                x = ((x - MEAN.to(device)) / STD.to(device)).contiguous(memory_format=torch.channels_last)
                for h, out in enumerate(model(x)):
                    outs[h].append(out.float().cpu().numpy())
    return [np.concatenate(o) if o else np.zeros((0, len(CLASSES[h]))) for h, o in enumerate(outs)]


MEAN = torch.tensor(IMAGENET_MEAN).view(1, 3, 1, 1)
STD = torch.tensor(IMAGENET_STD).view(1, 3, 1, 1)


def fit_temperature(logits: np.ndarray, targets: np.ndarray, classes: int) -> float:
    keep = targets >= 0
    if keep.sum() < 20:
        return 1.0
    z = torch.from_numpy(logits[keep][:, :classes]).float()
    y = torch.from_numpy(targets[keep]).long()
    log_t = torch.zeros(1, requires_grad=True)
    opt = torch.optim.LBFGS([log_t], lr=0.1, max_iter=100)

    def closure():
        opt.zero_grad()
        loss = F.cross_entropy(z / log_t.exp(), y)
        loss.backward()
        return loss

    opt.step(closure)
    return float(log_t.exp().clamp(0.25, 8.0).detach())


def head_scores(logits: list[np.ndarray], targets: np.ndarray, temps=(1.0, 1.0, 1.0)) -> dict:
    out = {}
    for h in range(3):
        keep = targets[:, h] >= 0
        if not keep.any():
            continue
        z = torch.from_numpy(logits[h][keep]).float() / temps[h]
        p = z.softmax(1).numpy()
        pred = p.argmax(1)
        truth = targets[keep, h]
        out[HEADS[h]] = {"n": int(keep.sum()), "accuracy": float((pred == truth).mean()), "ece": ece(truth, pred, p.max(1))}
    return out


def synthetic_eval(model, cache: Cache, device, temps, amp: bool, n: int = 1200, strength: float = 0.7, seed: int = 17) -> dict:
    """SYNTHETIC robustness: one ml/augment.py op (PIL, not the GPU training ops) at fixed strength on n test images."""
    import random

    from PIL import Image

    import augment

    rng = random.Random(seed)
    pick = sorted(random.Random(seed).sample(range(cache.n), min(n, cache.n)))
    out = {}
    for op in ("clean", *augment.OPS):
        images = []
        for i in pick:
            image = Image.fromarray(cache.pixels[i])
            images.append(np.asarray(image if op == "clean" else augment.OPS[op](image, rng, strength), dtype=np.uint8))
        sub = Cache.__new__(Cache)
        sub.pixels, sub.n = np.stack(images), len(pick)
        logits = logits_for(model, [sub], device, amp=amp)
        out[op] = head_scores(logits, cache.targets[pick], temps)
    return out


def mean_accuracy(scores: dict) -> float:
    accs = [v["accuracy"] for v in scores.values()]
    return float(np.mean(accs)) if accs else -1.0


class Prefetch:
    """Gathers uint8 batches on a background thread so the GPU never waits on numpy indexing."""

    def __init__(self, caches: list[Cache], order: np.ndarray, batch: int, device) -> None:
        self.q: queue.Queue = queue.Queue(maxsize=4)
        self.device = device
        offsets = np.cumsum([0] + [c.n for c in caches])
        self.work = (caches, offsets, order, batch)
        self.thread = threading.Thread(target=self._run, daemon=True)
        self.thread.start()

    def _run(self) -> None:
        caches, offsets, order, batch = self.work
        for start in range(0, len(order) - batch + 1, batch):
            idx = np.sort(order[start : start + batch])
            cid = np.searchsorted(offsets, idx, side="right") - 1
            pix = np.stack([caches[c].pixels[i - offsets[c]] for c, i in zip(cid, idx)])
            tgt = np.stack([caches[c].targets[i - offsets[c]] for c, i in zip(cid, idx)])
            self.q.put((torch.from_numpy(pix).pin_memory() if self.device.type == "cuda" else torch.from_numpy(pix), torch.from_numpy(tgt)))
        self.q.put(None)

    def __iter__(self):
        while True:
            item = self.q.get()
            if item is None:
                return
            yield item


def load_checkpoint(path: str, device):
    blob = torch.load(path, map_location="cpu", weights_only=False)
    model = RoadNet(pretrained=False, backbone=blob.get("backbone", BACKBONE))
    model.load_state_dict(blob["state_dict"])
    return model.to(device), blob


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--train", action="append", default=[], help="name=cachePrefix[:weight], repeatable")
    parser.add_argument("--val", action="append", default=[], help="cachePrefix for checkpoint selection and temperature")
    parser.add_argument("--eval", action="append", default=[], help="name=cachePrefix, scored after training, never trained on")
    parser.add_argument("--backbone", default=BACKBONE)
    parser.add_argument("--epochs", type=int, default=20)
    parser.add_argument("--batch", type=int, default=128)
    parser.add_argument("--lr", type=float, default=1e-3)
    parser.add_argument("--wd", type=float, default=0.01)
    parser.add_argument("--aug", default="strong2", choices=sorted(gpu_aug.PRESETS))
    parser.add_argument("--label-smoothing", type=float, default=0.1)
    parser.add_argument("--class-weights", choices=("none", "sqrt", "inv"), default="sqrt")
    parser.add_argument("--sampler", choices=("natural", "dataset_balanced"), default="natural")
    parser.add_argument("--ema", type=float, default=0.999, help="0 turns EMA off")
    parser.add_argument("--teacher", default="", help="checkpoint of a trained teacher for distillation")
    parser.add_argument("--kd-alpha", type=float, default=0.5)
    parser.add_argument("--kd-temp", type=float, default=2.0)
    parser.add_argument("--init", default="", help="start from this checkpoint (fine-tuning)")
    parser.add_argument("--select", choices=("best", "last"), default="best")
    parser.add_argument("--synthetic", action="append", default=[], help="eval set name to also score under SYNTHETIC corruptions")
    parser.add_argument("--seed", type=int, default=17)
    parser.add_argument("--no-pretrained", action="store_true")
    parser.add_argument("--device", default="auto")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()

    torch.manual_seed(args.seed)
    np.random.seed(args.seed)
    device = torch.device("cuda" if args.device == "auto" and torch.cuda.is_available() else ("cpu" if args.device == "auto" else args.device))
    use_amp = device.type == "cuda"

    train_specs = []
    for spec in args.train:
        name, _, rest = spec.partition("=")
        prefix, _, weight = rest.partition(":")
        train_specs.append((name, prefix, float(weight) if weight else 1.0))
    train = [Cache(n, p) for n, p, _ in train_specs]
    val = [Cache("val", p) for p in args.val]
    evals = [(n, Cache(n, p, in_ram=False)) for n, _, p in (e.partition("=") for e in args.eval)]
    targets = np.concatenate([c.targets for c in train])
    total = len(targets)
    summary = {
        "train": {c.name: c.n for c in train},
        "val": sum(c.n for c in val),
        "eval": {n: c.n for n, c in evals},
        "heads_labeled": {HEADS[h]: int((targets[:, h] >= 0).sum()) for h in range(3)},
    }
    print(json.dumps(summary), flush=True)

    model = RoadNet(pretrained=not args.no_pretrained and not args.init, backbone=args.backbone).to(device).to(memory_format=torch.channels_last)
    if args.init:
        blob = torch.load(args.init, map_location="cpu", weights_only=False)
        model.load_state_dict(blob["state_dict"])
    ema = copy.deepcopy(model) if args.ema > 0 else None
    teacher = None
    if args.teacher:
        teacher, _ = load_checkpoint(args.teacher, device)
        teacher.eval().to(memory_format=torch.channels_last)
        for p in teacher.parameters():
            p.requires_grad_(False)

    weights = []
    for h in range(3):
        counts = np.bincount(targets[targets[:, h] >= 0, h], minlength=len(CLASSES[h])).astype(float)
        present = counts > 0
        w = np.zeros_like(counts)
        if args.class_weights == "none":
            w[present] = 1.0
        elif args.class_weights == "inv":
            w[present] = counts[present].sum() / (present.sum() * counts[present])
        else:
            w[present] = np.sqrt(counts[present].sum() / (present.sum() * counts[present]))
        weights.append(torch.tensor(w, dtype=torch.float, device=device))

    if args.sampler == "dataset_balanced":
        per = np.concatenate([np.full(c.n, weight / c.n) for c, (_, _, weight) in zip(train, train_specs)])
        per = per / per.sum()
    else:
        per = None

    optimizer = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=args.wd)
    steps_per_epoch = total // args.batch
    total_steps = steps_per_epoch * args.epochs
    warmup = min(steps_per_epoch, 500)

    def lr_at(step: int) -> float:
        if step < warmup:
            return args.lr * (step + 1) / warmup
        progress = (step - warmup) / max(1, total_steps - warmup)
        return args.lr * (0.01 + 0.99 * 0.5 * (1 + np.cos(np.pi * progress)))

    scaler = torch.amp.GradScaler("cuda", enabled=use_amp)
    mean, std = MEAN.to(device), STD.to(device)
    history, best_score, best_state = [], -1.0, None
    step, started = 0, time.time()
    args.out.parent.mkdir(parents=True, exist_ok=True)
    eval_model = ema if ema is not None else model

    for epoch in range(args.epochs):
        model.train()
        order = np.random.choice(total, total, replace=True, p=per) if per is not None else np.random.permutation(total)
        loss_sum, seen = 0.0, 0
        for pix, tgt in Prefetch(train, order, args.batch, device):
            for group in optimizer.param_groups:
                group["lr"] = lr_at(step)
            x = pix.to(device, non_blocking=True).permute(0, 3, 1, 2).float().div_(255.0)
            tgt = tgt.to(device)
            x = gpu_aug.augment(x, args.aug)
            x = ((x - mean) / std).contiguous(memory_format=torch.channels_last)
            with torch.autocast(device.type, dtype=torch.float16, enabled=use_amp):
                heads = model(x)
                teacher_heads = teacher(x) if teacher is not None else None
            loss = x.new_zeros(())
            for h in range(3):
                logits = heads[h].float()
                valid = tgt[:, h] >= 0
                if bool(valid.any()):
                    ce = F.cross_entropy(logits[valid], tgt[valid, h], weight=weights[h], label_smoothing=args.label_smoothing)
                else:
                    ce = logits.sum() * 0
                if teacher_heads is not None:
                    n = TRAINED[h]
                    t_logits = teacher_heads[h].float()[:, :n]
                    kd = F.kl_div(F.log_softmax(logits[:, :n] / args.kd_temp, 1), F.softmax(t_logits / args.kd_temp, 1), reduction="batchmean") * args.kd_temp**2
                    ce = (1 - args.kd_alpha) * ce + args.kd_alpha * kd
                loss = loss + ce
            optimizer.zero_grad(set_to_none=True)
            scaler.scale(loss).backward()
            scaler.step(optimizer)
            scaler.update()
            if ema is not None:
                decay = min(args.ema, (1 + step) / (10 + step))
                with torch.no_grad():
                    for pe, pm in zip(ema.parameters(), model.parameters()):
                        pe.mul_(decay).add_(pm.detach(), alpha=1 - decay)
                    for be, bm in zip(ema.buffers(), model.buffers()):
                        be.copy_(bm)
            loss_sum += float(loss.detach()) * x.size(0)
            seen += x.size(0)
            step += 1
        row = {"epoch": epoch + 1, "loss": loss_sum / max(seen, 1), "seconds": round(time.time() - started, 1)}
        if val:
            val_targets = np.concatenate([c.targets for c in val])
            row["val"] = head_scores(logits_for(eval_model, val, device, amp=use_amp), val_targets)
            score = mean_accuracy(row["val"])
            row["val_mean_accuracy"] = score
            if score > best_score:
                best_score, best_state = score, {k: v.detach().cpu().clone() for k, v in eval_model.state_dict().items()}
        history.append(row)
        print(json.dumps(row), flush=True)

    if best_state is not None and args.select == "best":
        eval_model.load_state_dict(best_state)
    temps = [1.0, 1.0, 1.0]
    calibration = {}
    if val:
        val_logits = logits_for(eval_model, val, device, amp=use_amp)
        val_targets = np.concatenate([c.targets for c in val])
        for h in range(3):
            temps[h] = fit_temperature(val_logits[h], val_targets[:, h], len(CLASSES[h]))
        calibration = {"temperature": temps, "before": head_scores(val_logits, val_targets), "after": head_scores(val_logits, val_targets, temps)}
    torch.save(
        {
            "state_dict": eval_model.state_dict(), "backbone": args.backbone, "material_labels": list(MATERIAL),
            "friction_labels": list(FRICTION), "uneven_labels": list(UNEVEN), "mean": list(IMAGENET_MEAN),
            "std": list(IMAGENET_STD), "temperature": temps, "train": [s[0] for s in train_specs], "aug": args.aug,
        },
        args.out.with_suffix(".pt"),
    )

    for name, cache in evals:
        logits = logits_for(eval_model, [cache], device, amp=use_amp)
        probs = [torch.from_numpy(logits[h]).float().div(temps[h]).softmax(1).numpy() for h in range(3)]
        path = args.out.parent / f"{args.out.name}.{name}.csv"
        header = list(cache.rows[0].keys()) + [f"p_{HEADS[h]}_{c}" for h in range(3) for c in CLASSES[h]] + ["model", "corruption"]
        with path.open("w", newline="") as handle:
            writer = csv.writer(handle)
            writer.writerow(header)
            for i, row in enumerate(cache.rows):
                writer.writerow(list(row.values()) + [f"{v:.6f}" for h in range(3) for v in probs[h][i]] + [args.out.name, ""])
        print(f"wrote {path}", flush=True)

    synthetic = {name: synthetic_eval(eval_model, cache, device, temps, use_amp) for name, cache in evals if name in args.synthetic}
    metrics = {
        **summary, "synthetic": synthetic, "args": {k: str(v) if isinstance(v, Path) else v for k, v in vars(args).items()}, "device": str(device),
        "torch": torch.__version__, "history": history, "calibration": calibration,
        "train_seconds": round(time.time() - started, 1), "best_val_mean_accuracy": best_score,
        "params": int(sum(p.numel() for p in model.parameters())),
    }
    args.out.with_suffix(".metrics.json").write_text(json.dumps(metrics, indent=1) + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
