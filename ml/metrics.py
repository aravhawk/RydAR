"""Classification metrics in plain numpy: accuracy, macro-F1, confusion matrix,
expected calibration error (ECE), and cluster bootstrap confidence intervals.

Everything works on one head at a time. Labels are class indices; a negative
truth means the head was not labeled and the row is skipped.
"""

from __future__ import annotations

import numpy as np


def confusion(truth: np.ndarray, pred: np.ndarray, n_classes: int) -> np.ndarray:
    matrix = np.zeros((n_classes, n_classes), dtype=np.int64)
    np.add.at(matrix, (truth, pred), 1)
    return matrix


def accuracy(truth, pred) -> float:
    return float((truth == pred).mean()) if len(truth) else float("nan")


def per_class_f1(matrix: np.ndarray) -> np.ndarray:
    tp = np.diag(matrix).astype(float)
    precision = np.divide(tp, matrix.sum(axis=0), out=np.zeros_like(tp), where=matrix.sum(axis=0) > 0)
    recall = np.divide(tp, matrix.sum(axis=1), out=np.zeros_like(tp), where=matrix.sum(axis=1) > 0)
    denom = precision + recall
    return np.divide(2 * precision * recall, denom, out=np.zeros_like(tp), where=denom > 0)


def macro_f1(truth, pred, n_classes: int) -> float:
    """Mean F1 over classes that have at least one true example."""
    if not len(truth):
        return float("nan")
    matrix = confusion(truth, pred, n_classes)
    present = matrix.sum(axis=1) > 0
    return float(per_class_f1(matrix)[present].mean())


def ece(truth, pred, confidence, bins: int = 15) -> float:
    """Expected calibration error with equal-width confidence bins."""
    if not len(truth):
        return float("nan")
    edges = np.linspace(0.0, 1.0, bins + 1)
    index = np.clip(np.digitize(confidence, edges[1:-1]), 0, bins - 1)
    correct = (truth == pred).astype(float)
    total = 0.0
    for b in range(bins):
        keep = index == b
        if keep.any():
            total += keep.mean() * abs(correct[keep].mean() - confidence[keep].mean())
    return float(total)


def cluster_bootstrap(truth, pred, confidence, groups, n_classes: int, resamples: int = 1000, seed: int = 17):
    """95 percent percentile intervals for accuracy, macro-F1, and ECE.

    Rows are resampled by group (a video), not one by one, because neighboring
    frames from one drive are not independent. Rows with no group each count as
    their own group.
    """
    rng = np.random.default_rng(seed)
    labels = np.array([g if g else f"_row{i}" for i, g in enumerate(groups)])
    names = np.unique(labels)
    members = [np.flatnonzero(labels == name) for name in names]
    out = {"accuracy": [], "macro_f1": [], "ece": []}
    for _ in range(resamples):
        pick = rng.integers(0, len(names), len(names))
        rows = np.concatenate([members[i] for i in pick])
        t, p, c = truth[rows], pred[rows], confidence[rows]
        out["accuracy"].append(accuracy(t, p))
        out["macro_f1"].append(macro_f1(t, p, n_classes))
        out["ece"].append(ece(t, p, c))
    return {
        key: [float(np.nanpercentile(values, 2.5)), float(np.nanpercentile(values, 97.5))]
        for key, values in out.items()
    } | {"resamples": resamples, "clusters": int(len(names))}


def head_report(truth, probs, class_names, groups=None, resamples: int = 1000, seed: int = 17) -> dict:
    """truth: int array (negative = unlabeled). probs: (n, classes) softmax."""
    truth = np.asarray(truth)
    keep = truth >= 0
    truth, probs = truth[keep], np.asarray(probs)[keep]
    groups = [g for g, k in zip(groups, keep) if k] if groups is not None else [""] * len(truth)
    n = len(class_names)
    if not len(truth):
        return {"n": 0}
    pred = probs.argmax(axis=1)
    confidence = probs.max(axis=1)
    matrix = confusion(truth, pred, n)
    report = {
        "n": int(len(truth)),
        "accuracy": accuracy(truth, pred),
        "macro_f1": macro_f1(truth, pred, n),
        "ece": ece(truth, pred, confidence),
        "mean_confidence": float(confidence.mean()),
        "classes": list(class_names),
        "support": matrix.sum(axis=1).tolist(),
        "per_class_f1": per_class_f1(matrix).tolist(),
        "confusion_rows_truth_cols_pred": matrix.tolist(),
    }
    if resamples:
        report["ci95"] = cluster_bootstrap(truth, pred, confidence, groups, n, resamples, seed)
    return report
