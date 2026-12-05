#!/usr/bin/env python3
"""Audit an engine change that may only lower existing imperial spoken speeds."""

import argparse
import itertools
import re
from pathlib import Path

from corpus_faults import FAULTS, _max_in_window, findings, transform
from corpus_replay import read_rows, replay, stable_seed, write_rows


SPEED = re.compile(r"\b(\d+) mph\b")


def lowered_line(before, after):
    a, b = SPEED.search(before or ""), SPEED.search(after or "")
    return bool(a and b and int(b[1]) < int(a[1]) and SPEED.sub("MPH", before) == SPEED.sub("MPH", after))


def compare_rows(before, after):
    return {**after, "spoken": before["spoken"]} == before and lowered_line(before["spoken"], after["spoken"])


def variants(args):
    for drive in read_rows(args.drives):
        yield drive
        for fault in FAULTS if args.faults else ():
            yield transform(drive, fault, stable_seed(23, drive["id"], fault))


def keys(check):
    return {(v["kind"], v.get("curve"), v.get("visit"), v.get("fix")) for v in check["violations"]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("drives", "baseline", "candidate", "sqlite", "rydu", "work"):
        parser.add_argument(f"--{name}", type=lambda p: Path(p).resolve(), required=True)
    parser.add_argument("--launch", action="store_true", help="compare bundled-store playback without RYDU")
    parser.add_argument("--outline", type=lambda p: Path(p).resolve())
    parser.add_argument("--faults", action="store_true", help="run the full seed-23 fault matrix")
    args = parser.parse_args()
    args.work.mkdir(parents=True)
    args.arkansas = args.sqlite
    if args.outline is None:
        args.outline = args.work / "world.json"
        args.outline.write_text('{"rings":[[-179.9,-89,179.9,-89,179.9,89,-179.9,89,-179.9,-89]]}')
    args.timeout = 600
    total = fixes = changed = km_peak = minute_peak = 0
    rows = iter(variants(args))
    clean = None
    for index, batch in enumerate(iter(lambda: list(itertools.islice(rows, 48)), [])):
        folder = args.work / str(index)
        folder.mkdir()
        source = folder / "input.jsonl"
        write_rows(source, batch)
        arm = "launch" if args.launch else "old"
        runs = [(args.baseline, arm, "baseline"), (args.candidate, arm, "candidate")]
        if not args.launch:
            runs.append((args.candidate, "new", "parity"))
        outputs = [replay(args, binary, store, label, folder, source)[0] for binary, store, label in runs]
        for drive, before, after, *others in zip(batch, *(read_rows(p) for p in outputs), strict=True):
            drive_id = drive["id"]
            fault = drive.get("fault", {}).get("name", "clean")
            if not all(r["id"] == drive_id and len(r["fixes"]) == len(drive["fixes"])
                       for r in (before, after, *others)):
                raise ValueError(f"misaligned input and replay: {drive_id}/{fault}")
            a, b = before["fixes"], after["fixes"]
            if others and others[0]["fixes"] != b:
                raise ValueError(f"SQLite/RYDU mismatch: {drive_id}/{fault}")
            for i, (x, y) in enumerate(zip(a, b, strict=True)):
                if x == y:
                    continue
                if not compare_rows(x, y):
                    raise ValueError(f"unexpected change: {drive_id}/{fault}/{i}: {x} -> {y}")
                print("LOWER", drive_id, fault, i, x["spoken"], "=>", y["spoken"], flush=True)
                changed += 1
            if args.faults:
                if fault == "clean":
                    clean = drive, before, after
                d, frozen, candidate = clean
                added = keys(findings(d, candidate, drive, after)) - keys(findings(d, frozen, drive, before))
                if added:
                    raise ValueError(f"new fault-gate violations: {drive_id}/{fault}: {added}")
            if fault == "clean" and drive_id.startswith("hi-"):
                events = [(f, y) for f, y in zip(drive["fixes"], b, strict=True) if y["spoken"]]
                km_peak = max(km_peak, _max_in_window((f["s_m"] for f, _ in events), 1000))
                minute_peak = max(minute_peak, _max_in_window((y["t"] for _, y in events), 60))
            total += 1
            fixes += len(a)
        for output in outputs:
            output.unlink()
        print(f"AUDITED {total} drives, {fixes} fixes, {changed} lowered; Hawaiʻi peaks {km_peak}/km and {minute_peak}/min",
              flush=True)
    if km_peak > 12 or minute_peak > 8:
        raise ValueError("Hawaiʻi density exceeds a release limit")


if __name__ == "__main__":
    main()
