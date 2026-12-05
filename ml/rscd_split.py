"""Day-level train, validation, and test split for RSCD.

RSCD file names start with the capture date (YYYYMMDD, then HHMMSS). Frames
from one day come from the same drives, so a random split puts near-duplicate
neighboring frames on both sides of the cut. Here a whole day goes to one side.
This follows the per-acquisition-day idea in MiviaLab/Road-Surface-Dataset-per-day-split.
A day is a proxy for a drive, not a guarantee of a different road: the same
routes were driven on many days, so this is stricter than a random cut but
weaker than a different city.

assign_days() searches seeds in order and keeps the first assignment where
every class has at least MIN_DAYS days and MIN_IMAGES images in validation and
in test, and validation and test each hold 8 to 20 percent of all images. The result depends only on the file list and the seed range, so
anyone with the same zip gets the same split.
"""

from __future__ import annotations

import random
import re

DATE = re.compile(r"^(\d{8})(\d{2})?")
MIN_DAYS = 2
MIN_IMAGES = 40


def parse_name(filename: str) -> tuple[str, int | None]:
    """File name to (day, hour). Hour is None when the name has no time."""
    match = DATE.match(filename)
    if not match:
        raise ValueError(f"No date in {filename!r}")
    return match.group(1), int(match.group(2)) if match.group(2) else None


def clock_period(hour: int | None) -> str:
    """Local clock time as a lighting proxy. Beijing sunrise runs about 05:00 to 07:30 and sunset 17:30 to 19:45
    over January to July, so 06-07 and 17-19 are mixed light. This is a proxy, not a measured light level."""
    if hour is None:
        return "unknown"
    if 8 <= hour <= 16:
        return "day"
    if hour in (6, 7, 17, 18, 19):
        return "dawn_dusk"
    return "night"


def assign_days(
    class_days: dict[str, dict[str, int]],
    val_fraction: float = 0.15,
    test_fraction: float = 0.15,
    max_seeds: int = 200000,
    image_share: tuple[float, float] = (0.08, 0.2),
) -> tuple[dict[str, str], int]:
    """class_days[class][day] is an image count. Returns ({day: split}, seed)."""
    days = sorted({day for counts in class_days.values() for day in counts})
    n_val, n_test = round(len(days) * val_fraction), round(len(days) * test_fraction)
    for seed in range(max_seeds):
        order = days[:]
        random.Random(seed).shuffle(order)
        split = {d: "val" for d in order[:n_val]}
        split.update({d: "test" for d in order[n_val : n_val + n_test]})
        split.update({d: "train" for d in order[n_val + n_test :]})
        totals = {side: 0 for side in ("train", "val", "test")}
        for counts in class_days.values():
            for d, c in counts.items():
                totals[split[d]] += c
        grand = sum(totals.values())
        if not all(image_share[0] <= totals[side] / grand <= image_share[1] for side in ("val", "test")):
            continue
        if all(
            all(
                sum(1 for d, c in counts.items() if split[d] == side and c >= 1) >= MIN_DAYS
                and sum(c for d, c in counts.items() if split[d] == side) >= MIN_IMAGES
                for side in ("val", "test")
            )
            and sum(1 for d in counts if split[d] == "train") >= MIN_DAYS
            for counts in class_days.values()
        ):
            return split, seed
    raise RuntimeError("No day assignment covers every class; lower MIN_DAYS or MIN_IMAGES")
