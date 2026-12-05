#!/usr/bin/env python3
"""Audit the scoped Blue Ridge speech-only rewrite against integration and both stores."""

import argparse
from pathlib import Path

from corpus_replay import read_rows


OLD = "Curves ahead for the next 550 feet, keep it under 8 mph."
NEW = "Curves ahead for the next 800 feet, keep it under 8 mph."
MEMBERS = {"37021-17-232285", "37021-17-232286"}
TARGET = "37021-17-232286"


def check_fix(before, after):
    if before == after:
        return False
    assert before["spoken"] == OLD and after == before | {"spoken": NEW}, (before, after)
    assert {member["id"] for member in before["warned"]} == MEMBERS
    return True


def audit(inputs, baseline, rydu, sqlite):
    count = changed = 0
    for drive, old, new, sql in zip(inputs, baseline, rydu, sqlite, strict=True):
        name = drive["id"]
        assert name == old["id"] == new["id"] == sql["id"]
        assert new["fixes"] == sql["fixes"], name
        delta = 0
        for fix, before, after in zip(drive["fixes"], old["fixes"], new["fixes"], strict=True):
            if not check_fix(before, after):
                continue
            assert name == "nc-blue-ridge-forward" or name.startswith("nc-blue-ridge-forward-p"), name
            entry = drive["curve_spans"][TARGET][0]["entry_m"]
            lead = entry - fix["s_m"]
            assert 550 * 0.3048 < lead <= 800 * 0.3048, (name, lead)
            print(f"{name} t={after['t']}: {lead:.2f} m to entry")
            delta += 1
        assert delta <= 1, name
        changed += delta
        count += 1
    return count, changed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ("inputs", "baseline", "rydu", "sqlite"):
        parser.add_argument(arg, type=Path)
    args = parser.parse_args()
    counts = audit(*(read_rows(getattr(args, arg)) for arg in ("inputs", "baseline", "rydu", "sqlite")))
    print(f"{counts[1]} rewritten drives out of {counts[0]}; candidate SQLite/RYDU fixes identical")
    assert counts == (2120, 10), counts


if __name__ == "__main__":
    main()
