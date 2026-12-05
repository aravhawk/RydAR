"""Shared helpers for reading prediction CSVs and slicing them. Used by analyze.py and the Kaggle summary."""

from __future__ import annotations

import csv
import re
import sys
from pathlib import Path

import numpy as np

ML = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ML))

from labels import FRICTION, MATERIAL, UNEVEN, parse_head_label  # noqa: E402
from metrics import accuracy, confusion, ece, head_report  # noqa: E402

HEADS = ("material", "friction", "uneven")
CLASSES = (MATERIAL, FRICTION, UNEVEN)
# Classes the training sets never label. A head reports over the trained classes only.
PATCH_NAMES = ("far-left", "far-mid-left", "far-mid-right", "far-right", "near-left", "near-mid-left", "near-mid-right", "near-right")


class Preds:
    """One prediction CSV: truth indices (-1 = unlabeled), probabilities, and the metadata columns."""

    def __init__(self, path: Path) -> None:
        with Path(path).open(newline="") as handle:
            self.rows = list(csv.DictReader(handle))
        self.path = Path(path)
        self.n = len(self.rows)
        self.truth = [np.array([parse_head_label(h, r[HEADS[h]]) for r in self.rows]) for h in range(3)]
        self.probs = [np.array([[float(r[f"p_{HEADS[h]}_{c}"]) for c in CLASSES[h]] for r in self.rows]) for h in range(3)]
        self.groups = [r.get("group", "") for r in self.rows]

    def column(self, name: str) -> np.ndarray:
        return np.array([r.get(name, "") for r in self.rows])

    def patch_position(self) -> np.ndarray:
        out = []
        for r in self.rows:
            match = re.search(r"_(\d)\.jpg$", r["image"])
            out.append(PATCH_NAMES[int(match.group(1))] if match and r.get("source") == "rscd_testseq" else "")
        return np.array(out)

    def trained_probs(self, head: int, classes_trained: int) -> np.ndarray:
        """Probabilities renormalized over the first classes_trained classes (drops cant_tell, which no set labels)."""
        p = self.probs[head][:, :classes_trained]
        return p / p.sum(axis=1, keepdims=True).clip(1e-9)


TRAINED = (2, 4, 3)


def aurc(confidence: np.ndarray, correct: np.ndarray) -> float:
    order = np.argsort(-confidence, kind="stable")
    errors = np.cumsum(~correct[order])
    return float((errors / np.arange(1, len(order) + 1)).mean())


def head_numbers(p: Preds, head: int, mask: np.ndarray | None = None, ci: bool = False) -> dict:
    keep = p.truth[head] >= 0
    if mask is not None:
        keep = keep & mask
    if not keep.any():
        return {"n": 0}
    truth = p.truth[head][keep]
    probs = p.probs[head][keep]
    groups = [g for g, k in zip(p.groups, keep) if k]
    pred = probs.argmax(axis=1)
    conf = probs.max(axis=1)
    classes = len(CLASSES[head])
    present = np.bincount(truth, minlength=classes) > 0
    matrix = confusion(truth, pred, classes)
    tp = np.diag(matrix).astype(float)
    recall = np.divide(tp, matrix.sum(axis=1), out=np.zeros_like(tp), where=matrix.sum(axis=1) > 0)
    out = {
        "n": int(keep.sum()),
        "accuracy": accuracy(truth, pred),
        "macro_recall": float(recall[present].mean()),
        "recall": [float(r) if p else None for r, p in zip(recall, present)],
        "ece": ece(truth, pred, conf),
        "aurc": aurc(conf, pred == truth),
        "majority_baseline": float(np.bincount(truth).max() / len(truth)),
    }
    if ci:
        report = head_report(truth, probs, CLASSES[head], groups=groups, resamples=500)
        out["ci95"] = report["ci95"]
        out["macro_f1"] = report["macro_f1"]
    return out


def risk_coverage(p: Preds, head: int, coverages=(1.0, 0.9, 0.8, 0.7, 0.5)) -> dict:
    keep = p.truth[head] >= 0
    truth, probs = p.truth[head][keep], p.probs[head][keep]
    pred, conf = probs.argmax(axis=1), probs.max(axis=1)
    order = np.argsort(-conf, kind="stable")
    correct = (pred == truth)[order]
    out = {}
    for c in coverages:
        k = max(1, int(round(c * len(order))))
        out[f"{int(c * 100)}"] = {"accuracy": float(correct[:k].mean()), "threshold": float(conf[order][k - 1])}
    return out
