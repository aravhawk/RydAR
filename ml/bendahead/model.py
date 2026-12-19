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


def fit_numpy(net, data, *, epochs, lr, l2, where_weight, batch, seed, val_score=None, patience=5, log=None):
    """Same objective, initialization, shuffle order, and Adam steps as `BendNet.fit`, vectorized.

    Used for real Argoverse runs, where the pure-Python loop would take hours.
    `test_bendahead.test_numpy_trainer_matches_python` checks the two agree.
    """
    import numpy as np

    rng = random.Random(seed)
    X = np.array([d[0] for d in data], dtype=np.float64)
    Y = np.array([d[1] for d in data], dtype=np.float64)
    has_d = np.array([d[2] is not None for d in data])
    D = np.array([(d[2] if d[2] is not None else 0.0) / ONSET_SCALE_M for d in data], dtype=np.float64)
    W = np.array(net.W, dtype=np.float64)
    b = np.array(net.b, dtype=np.float64)
    wc = np.array(net.wc, dtype=np.float64)
    bc = float(net.bc)
    wr = np.array(net.wr, dtype=np.float64)
    br = float(net.br)

    def pack():
        return [W, b, wc, np.array([bc]), wr, np.array([br])]

    params = pack()
    m = [np.zeros_like(p) for p in params]
    v = [np.zeros_like(p) for p in params]
    step = 0
    best = (-math.inf, None, 0)
    bad = 0
    idx = list(range(len(data)))

    def sync():
        net.W = W.tolist()
        net.b = b.tolist()
        net.wc = wc.tolist()
        net.bc = float(params[3][0])
        net.wr = wr.tolist()
        net.br = float(params[5][0])

    for ep in range(epochs):
        rng.shuffle(idx)
        for start in range(0, len(idx), batch):
            chunk = np.array(idx[start : start + batch])
            x, y, hd, d = X[chunk], Y[chunk], has_d[chunk], D[chunk]
            h = np.tanh(x @ W.T + b)
            logit = h @ wc + params[3][0]
            p = np.where(logit >= 0, 1 / (1 + np.exp(-np.abs(logit))), np.exp(-np.abs(logit)) / (1 + np.exp(-np.abs(logit))))
            gl = p - y
            gr = np.zeros_like(gl)
            if where_weight > 0:
                err = h @ wr + params[5][0] - d
                gr = np.where(hd, where_weight * np.clip(err, -1.0, 1.0), 0.0)
            gh = (np.outer(gl, wc) + np.outer(gr, wr)) * (1 - h * h)
            inv = 1.0 / len(chunk)
            grads = [gh.T @ x, gh.sum(0), h.T @ gl, np.array([gl.sum()]), h.T @ gr, np.array([gr.sum()])]
            step += 1
            c1, c2 = 1 - 0.9 ** step, 1 - 0.999 ** step
            for k, (prm, g) in enumerate(zip(params, grads)):
                g = g * inv + l2 * prm
                m[k] = 0.9 * m[k] + 0.1 * g
                v[k] = 0.999 * v[k] + 0.001 * g * g
                prm -= lr * (m[k] / c1) / (np.sqrt(v[k] / c2) + 1e-8)
        sync()
        if val_score is not None:
            s = val_score(net)
            if log:
                log(f"epoch {ep + 1}: val {s:.4f}")
            if s > best[0]:
                best, bad = (s, net._flat(), ep + 1), 0
            else:
                bad += 1
                if bad >= patience:
                    break
    if val_score is not None:
        net._load_flat(best[1])
        return {"best_val": best[0], "best_epoch": best[2]}
    return {"best_val": None, "best_epoch": epochs}


def predict_many(net, X):
    """`predict` over many rows: numpy when installed, else a loop. Returns two lists."""
    try:
        import numpy as np
    except ImportError:
        out = [net.predict(x) for x in X]
        return [o[0] for o in out], [o[1] for o in out]
    if len(X) == 0:
        return [], []

    W, b = np.array(net.W), np.array(net.b)
    h = np.tanh(np.asarray(X, dtype=np.float64) @ W.T + b)
    logit = h @ np.array(net.wc) + net.bc
    reg = h @ np.array(net.wr) + net.br
    p = 1 / (1 + np.exp(-np.clip(logit, -500, 500)))
    return p.tolist(), np.clip(reg * ONSET_SCALE_M, 0.0, ONSET_MAX_M).tolist()
