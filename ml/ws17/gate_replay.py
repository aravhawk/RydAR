#!/usr/bin/env python3
"""Replay the app's temporal smoothing (DashConsensus in ios/RydAR/DashVision.swift) on prediction files.

    python3 ml/ws17/gate_replay.py --preds a.rscd_testseq.csv --stream sequence --out replay.json

A stream is the frames of one drive in time order: for the RSCD test sequences one stream per (sequence, patch
position) of 30 frames, for other sets one stream per group (50-frame block) in file order. The window is the
last six frames. Friction and unevenness are accepted when four of six agree and the weakest agreeing vote clears
0.8. Material goes to unpaved on three of six unpaved votes with a mean unpaved probability of at least 0.7 and
back to paved on five of six paved votes with that mean under 0.7. The app's curve-approach hold is not applied:
these sets have no curve boundary. `--abstain T` makes any frame whose top probability is below T a vote for
nothing, like DashAbstain in the app.

Reports, per head and setting: coverage (share of frames with an accepted reading), accuracy of the accepted
readings against that frame's label, and for the three calls that change the app (unpaved, water or snow/ice,
severe) the recall of real events and the false-alarm rate on frames without the event. The frame rate of the
sequences is not the phone's 5 fps, so this shows how much smoothing helps, not what the phone would do.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from collections import defaultdict
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from slices import HEADS, Preds  # noqa: E402

WINDOW = 6


class Gate:
    def __init__(self, role: str, threshold: float, abstain: float | None) -> None:
        self.role, self.threshold, self.abstain = role, threshold, abstain
        self.votes: list[tuple[int, float]] = []
        self.unpaved: list[float] = []
        self.label: int | None = None
        self.latched = 0.0

    def observe(self, probs: np.ndarray) -> int | None:
        best = int(probs.argmax())
        conf = float(probs[best])
        unsure = self.abstain is not None and conf < self.abstain
        self.votes = (self.votes + [(-1 if unsure else best, conf)])[-WINDOW:]
        if self.role == "material":
            self.unpaved = (self.unpaved + [float(probs[1])])[-WINDOW:]
            return self._material()
        return self._symmetric()

    def _symmetric(self) -> int | None:
        if len(self.votes) < WINDOW:
            return None
        grouped: dict[int, list[float]] = defaultdict(list)
        for label, conf in self.votes:
            if label >= 0:
                grouped[label].append(conf)
        if not grouped:
            return None
        winner = max(grouped.items(), key=lambda kv: len(kv[1]))
        if len(winner[1]) < 4 or min(winner[1]) < self.threshold:
            return None
        return winner[0]

    def _material(self) -> int | None:
        if len(self.votes) < WINDOW:
            return self.label
        unpaved = sum(1 for label, _ in self.votes if label == 1)
        paved = sum(1 for label, _ in self.votes if label == 0)
        mean = sum(self.unpaved) / WINDOW
        if self.label != 1:
            if unpaved >= 3 and mean >= self.threshold:
                self.label = 1
            elif self.label is None and paved >= 5 and mean < self.threshold:
                self.label = 0
        elif paved >= 5 and mean < self.threshold:
            self.label = 0
        return self.label


def streams(p: Preds, kind: str) -> dict[str, list[int]]:
    out: dict[str, list[int]] = defaultdict(list)
    for i, row in enumerate(p.rows):
        if kind == "sequence":
            match = re.search(r"_(\d)\.jpg$", row["image"])
            key = f"{row['group']}#{match.group(1) if match else 0}"
        else:
            key = row["group"] or "all"
        out[key].append(i)
    for key, idx in out.items():
        idx.sort(key=lambda i: p.rows[i]["image"])
    return out


ACTIONS = {"unpaved": (0, {1}), "water_or_snow": (1, {2, 3}), "severe": (2, {2})}


def replay(p: Preds, kind: str, abstain: float | None, gated: bool = True) -> dict:
    thresholds = (0.7, 0.8, 0.8)
    accepted = [np.full(p.n, -2) for _ in range(3)]
    for idx in streams(p, kind).values():
        gates = [Gate("material" if h == 0 else "sym", thresholds[h], abstain) for h in range(3)]
        for i in idx:
            for h in range(3):
                probs = p.probs[h][i]
                if not gated:
                    unsure = abstain is not None and probs.max() < abstain
                    accepted[h][i] = -2 if unsure else int(probs.argmax())
                    continue
                label = gates[h].observe(probs)
                accepted[h][i] = -2 if label is None else label
    out: dict = {}
    for h, head in enumerate(HEADS):
        keep = p.truth[h] >= 0
        if not keep.any():
            continue
        got = accepted[h][keep] >= 0
        truth = p.truth[h][keep]
        out[head] = {
            "frames": int(keep.sum()),
            "coverage": float(got.mean()),
            "accuracy_of_accepted": float((accepted[h][keep][got] == truth[got]).mean()) if got.any() else None,
        }
    for name, (h, positives) in ACTIONS.items():
        keep = p.truth[h] >= 0
        events = np.isin(p.truth[h][keep], list(positives))
        if not events.any():
            continue
        fired = np.isin(accepted[h][keep], list(positives))
        out[f"call_{name}"] = {
            "events": int(events.sum()), "recall": float((fired & events).sum() / events.sum()),
            "false_alarm_rate": float((fired & ~events).sum() / max(1, (~events).sum())),
            "precision": float((fired & events).sum() / fired.sum()) if fired.any() else None,
        }
    return out


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--preds", type=Path, required=True)
    parser.add_argument("--stream", choices=("sequence", "group"), default="group")
    parser.add_argument("--abstain", type=float, action="append", default=[])
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    p = Preds(args.preds)
    result = {"per_frame_argmax": replay(p, args.stream, None, gated=False), "app_gate": replay(p, args.stream, None)}
    for t in args.abstain:
        result[f"per_frame_abstain_{t}"] = replay(p, args.stream, t, gated=False)
        result[f"app_gate_abstain_{t}"] = replay(p, args.stream, t)
    args.out.write_text(json.dumps(result, indent=1) + "\n")
    print(json.dumps({k: {h: v.get("accuracy_of_accepted", v.get("recall")) for h, v in r.items()} for k, r in result.items()}, indent=1)[:2500])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
