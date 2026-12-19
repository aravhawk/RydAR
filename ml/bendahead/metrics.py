"""Ranking and error metrics, standard library only."""

from __future__ import annotations

import hashlib
import math
import random
from collections import defaultdict
from functools import cache


@cache
def _tiebreak(key: str) -> str:
    return hashlib.sha256(key.encode()).hexdigest()


def bend_table(rows, score_of):
    """Per bend: mean score over passes, slowdown passes, passes."""
    acc = defaultdict(lambda: [0.0, 0, 0])
    for r in rows:
        a = acc[r["bend_key"]]
        a[0] += score_of(r)
        a[1] += r["label"]["slowdown"]
        a[2] += 1
    return {k: (s / n, pos, n) for k, (s, pos, n) in acc.items()}


def catch_at(table, frac=0.10, keys=None):
    """Share of slowdown passes at the top `frac` of bends by score.

    `keys` lets a bootstrap pass a resampled list (with repeats) of bend keys.
    Ties break by a hash of the key, so the result does not depend on input order.
    """
    keys = list(table) if keys is None else list(keys)
    total = sum(table[k][1] for k in keys)
    if not keys or total == 0:
        return float("nan")
    order = sorted(range(len(keys)), key=lambda i: (-table[keys[i]][0], _tiebreak(keys[i]), i))
    top = math.ceil(frac * len(keys))
    return sum(table[keys[i]][1] for i in order[:top]) / total


def auroc(labels, scores):
    pos = sum(labels)
    neg = len(labels) - pos
    if pos == 0 or neg == 0:
        return float("nan")
    order = sorted(range(len(scores)), key=scores.__getitem__)
    ranks = [0.0] * len(scores)
    i = 0
    while i < len(order):
        j = i
        while j + 1 < len(order) and scores[order[j + 1]] == scores[order[i]]:
            j += 1
        for k in range(i, j + 1):
            ranks[order[k]] = (i + j) / 2 + 1
        i = j + 1
    rank_pos = sum(r for r, y in zip(ranks, labels) if y)
    return (rank_pos - pos * (pos + 1) / 2) / (pos * neg)


def average_precision(labels, scores):
    pos = sum(labels)
    if pos == 0:
        return float("nan")
    order = sorted(range(len(scores)), key=lambda i: -scores[i])
    hits, ap = 0, 0.0
    for rank, i in enumerate(order, 1):
        if labels[i]:
            hits += 1
            ap += hits / rank
    return ap / pos


def brier(labels, probs):
    return sum((p - y) ** 2 for p, y in zip(probs, labels)) / len(labels) if labels else float("nan")


def mae(truth, pred):
    pairs = [(t, p) for t, p in zip(truth, pred) if t is not None]
    return sum(abs(t - p) for t, p in pairs) / len(pairs) if pairs else float("nan")


def bootstrap_catch_diff(table_a, table_b, frac, seed, draws):
    """95% interval of catch(a) - catch(b), resampling bends with replacement."""
    keys = sorted(table_a)
    rng = random.Random(seed)
    diffs = []
    for _ in range(draws):
        sample = [keys[rng.randrange(len(keys))] for _ in keys]
        a, b = catch_at(table_a, frac, sample), catch_at(table_b, frac, sample)
        if not (math.isnan(a) or math.isnan(b)):
            diffs.append(a - b)
    if not diffs:
        return (float("nan"), float("nan"))
    diffs.sort()
    return diffs[int(0.025 * (len(diffs) - 1))], diffs[int(0.975 * (len(diffs) - 1))]


def bootstrap_mae_diff(rows, pred_a, pred_b, seed, draws):
    """95% interval of MAE(a) - MAE(b) on slowdown passes, resampling bends."""
    by_bend = defaultdict(list)
    for r in rows:
        if r["label"]["onset_m"] is not None:
            by_bend[r["bend_key"]].append(r)
    keys = sorted(by_bend)
    if not keys:
        return (float("nan"), float("nan"))
    rng = random.Random(seed)
    diffs = []
    for _ in range(draws):
        ea = eb = n = 0.0
        for _ in keys:
            for r in by_bend[keys[rng.randrange(len(keys))]]:
                t = r["label"]["onset_m"]
                ea += abs(t - pred_a(r))
                eb += abs(t - pred_b(r))
                n += 1
        diffs.append((ea - eb) / n)
    diffs.sort()
    return diffs[int(0.025 * (len(diffs) - 1))], diffs[int(0.975 * (len(diffs) - 1))]
