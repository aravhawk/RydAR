"""BendNet: one tanh hidden layer over the travel-order curvature profile, two heads.

* `whether`: logit that drivers slow by >= 3 m/s before entry. Used to rank bends.
* `where`: meters before entry where that slowdown starts (trained on slowdown passes only).

The ablation is this same class fed `geometry.order_free(profile)`. The network
is small enough (about 700 weights) to train in pure Python and to run on the
phone without Core ML; `swift/` holds the matching Swift forward pass.
"""

from __future__ import annotations

import hashlib
import json
import math
import random

ONSET_SCALE_M = 20.0
ONSET_MAX_M = 60.0


def _sigmoid(z):
    if z >= 0:
        return 1.0 / (1.0 + math.exp(-z))
    e = math.exp(z)
    return e / (1.0 + e)


class BendNet:
    def __init__(self, n_in, hidden, seed):
        rng = random.Random(seed)
        lim = math.sqrt(6.0 / (n_in + hidden))
        self.n_in, self.hidden = n_in, hidden
        self.W = [[rng.uniform(-lim, lim) for _ in range(n_in)] for _ in range(hidden)]
        self.b = [0.0] * hidden
        lim2 = math.sqrt(6.0 / (hidden + 1))
        self.wc = [rng.uniform(-lim2, lim2) for _ in range(hidden)]
        self.bc = 0.0
        self.wr = [rng.uniform(-lim2, lim2) for _ in range(hidden)]
        self.br = 1.0  # 20 m, a plausible start for onset distance

    # parameters as one flat list of (container, index) for Adam
    def _flat(self):
        out = []
        for row in self.W:
            out.extend(row)
        out.extend(self.b)
        out.extend(self.wc)
        out.append(self.bc)
        out.extend(self.wr)
        out.append(self.br)
        return out

    def _load_flat(self, v):
        k = 0
        for row in self.W:
            for j in range(self.n_in):
                row[j] = v[k]
                k += 1
        for i in range(self.hidden):
            self.b[i] = v[k]
            k += 1
        for i in range(self.hidden):
            self.wc[i] = v[k]
            k += 1
        self.bc = v[k]
        k += 1
        for i in range(self.hidden):
            self.wr[i] = v[k]
            k += 1
        self.br = v[k]

    @property
    def n_params(self):
        return self.hidden * self.n_in + 3 * self.hidden + 2

    def _hidden(self, x):
        return [math.tanh(sum(w * xi for w, xi in zip(row, x)) + bi) for row, bi in zip(self.W, self.b)]

    def predict(self, x):
        """(probability of a slowdown, onset meters before entry)."""
        h = self._hidden(x)
        logit = sum(w * hi for w, hi in zip(self.wc, h)) + self.bc
        reg = sum(w * hi for w, hi in zip(self.wr, h)) + self.br
        return _sigmoid(logit), min(ONSET_MAX_M, max(0.0, reg * ONSET_SCALE_M))

    def fit(self, data, *, epochs, lr, l2, where_weight, batch, seed, val=None, val_score=None, patience=5, log=None):
        """Adam on BCE + where_weight * Huber(onset), L2 on weights.

        data: list of (x, y, onset_m or None). `val_score(model) -> float`, higher is
        better, picks the epoch; the best epoch's weights are kept.
        """
        rng = random.Random(seed)
        theta = self._flat()
        m = [0.0] * len(theta)
        v = [0.0] * len(theta)
        step = 0
        best = (-math.inf, list(theta), 0)
        bad = 0
        n_in, H = self.n_in, self.hidden
        idx = list(range(len(data)))
        for ep in range(epochs):
            rng.shuffle(idx)
            for start in range(0, len(idx), batch):
                chunk = idx[start : start + batch]
                grad = [0.0] * len(theta)
                for i in chunk:
                    x, y, d = data[i]
                    h = self._hidden(x)
                    logit = sum(w * hi for w, hi in zip(self.wc, h)) + self.bc
                    p = _sigmoid(logit)
                    gl = p - y
                    gr = 0.0
                    if d is not None and where_weight > 0:
                        reg = sum(w * hi for w, hi in zip(self.wr, h)) + self.br
                        err = reg - d / ONSET_SCALE_M
                        gr = where_weight * (err if abs(err) <= 1 else math.copysign(1.0, err))
                    base_c = H * n_in + H
                    base_r = base_c + H + 1
                    for j in range(H):
                        grad[base_c + j] += gl * h[j]
                        grad[base_r + j] += gr * h[j]
                        gh = (gl * self.wc[j] + gr * self.wr[j]) * (1 - h[j] * h[j])
                        if gh:
                            row = j * n_in
                            for q in range(n_in):
                                grad[row + q] += gh * x[q]
                            grad[H * n_in + j] += gh
                    grad[base_c + H] += gl
                    grad[base_r + H] += gr
                step += 1
                inv = 1.0 / len(chunk)
                b1, b2 = 0.9, 0.999
                c1, c2 = 1 - b1 ** step, 1 - b2 ** step
                for k in range(len(theta)):
                    gk = grad[k] * inv + l2 * theta[k]
                    m[k] = b1 * m[k] + (1 - b1) * gk
                    v[k] = b2 * v[k] + (1 - b2) * gk * gk
                    theta[k] -= lr * (m[k] / c1) / (math.sqrt(v[k] / c2) + 1e-8)
                self._load_flat(theta)
            if val_score is not None:
                s = val_score(self)
                if log:
                    log(f"epoch {ep + 1}: val {s:.4f}")
                if s > best[0]:
                    best, bad = (s, list(theta), ep + 1), 0
                else:
                    bad += 1
                    if bad >= patience:
                        break
        if val_score is not None:
            self._load_flat(best[1])
            return {"best_val": best[0], "best_epoch": best[2]}
        return {"best_val": None, "best_epoch": epochs}

    def to_dict(self, **meta):
        d = {"format": "bendnet-v1", "n_in": self.n_in, "hidden": self.hidden,
             "W": self.W, "b": self.b, "wc": self.wc, "bc": self.bc, "wr": self.wr, "br": self.br,
             "onset_scale_m": ONSET_SCALE_M, "onset_max_m": ONSET_MAX_M}
        d.update(meta)
        return d

    @classmethod
    def from_dict(cls, d):
        net = cls(d["n_in"], d["hidden"], 0)
        net.W = [list(r) for r in d["W"]]
        net.b, net.wc, net.wr = list(d["b"]), list(d["wc"]), list(d["wr"])
        net.bc, net.br = d["bc"], d["br"]
        return net

    def sha256(self):
        body = json.dumps(self.to_dict(), sort_keys=True, separators=(",", ":")).encode()
        return hashlib.sha256(body).hexdigest()
