#!/usr/bin/env python3
"""Recheck a two-row clean/fault reproducer with the actual Swift replay."""

import argparse
import json
from pathlib import Path
import subprocess
import tempfile

from corpus_faults import findings, minimize_failure
from corpus_replay import OUTLINE_AR, SQLITE_AR, read_rows, write_rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("replay", type=Path)
    parser.add_argument("input", type=Path)
    parser.add_argument("--expect-clear", action="store_true", help="fail if the case still violates a property")
    parser.add_argument("--arm", default="launch", choices=("launch", "old", "new"))
    parser.add_argument("--sqlite", type=Path)
    parser.add_argument("--rydu", type=Path)
    parser.add_argument("--reduce", help="retain the selected violation kind while deleting fixes")
    parser.add_argument("--curve", help="restrict reduction to a member ID")
    parser.add_argument("--reduced-out", type=Path)
    parser.add_argument("--max-trials", type=int, default=40)
    args = parser.parse_args()
    if bool(args.reduce) != bool(args.reduced_out) or args.max_trials < 1:
        parser.error("reduction requires --reduce KIND, --reduced-out and a positive trial budget")
    if args.arm != "launch" and not (args.sqlite and args.rydu):
        parser.error("selecting old or new requires --sqlite and --rydu")
    clean, fault = read_rows(args.input)
    with tempfile.TemporaryDirectory(prefix="drive-corpus-case-") as path:
        source, output = (Path(path) / name for name in ("input.jsonl", "output.jsonl"))

        def observe(drives):
            write_rows(source, drives)
            command = [str(args.replay.resolve()), "corpus", "--input", str(source), "--out", str(output),
                       "--scratch", path, "--arm", args.arm,
                       "--arkansas-legacy", str(SQLITE_AR), "--arkansas-outline", str(OUTLINE_AR)]
            if args.arm != "launch":
                command += ["--old", str(args.sqlite), "--rydu", str(args.rydu)]
            subprocess.run(command, check=True, timeout=60)
            return list(read_rows(output))

        clean_out, fault_out = observe([clean, fault])
        checks = {"clean": findings(clean, clean_out, clean, clean_out),
                  "fault": findings(clean, clean_out, fault, fault_out)}
        if args.reduce:
            def has_violation(result):
                return any(v["kind"] == args.reduce and (not args.curve or v["curve"] == args.curve)
                           for v in result["violations"])

            if not has_violation(checks["fault"]):
                parser.error("selected violation did not reproduce")
            recovery = checks["fault"]["recovery"]
            protected = []
            if recovery and args.reduce == "missing_warning_after_dropout":
                outage = fault["fault"]
                targets = {args.curve} if args.curve else set(recovery["missing_curves"])
                last_opportunity = max(
                    f["t"] for f in clean_out["fixes"]
                    if f["t"] >= recovery["gps_ready_t"] and targets.intersection(w["id"] for w in f["warned"])
                )
                end_station = max((span["exit_m"] for curve in targets
                                   for span in clean.get("curve_spans", {}).get(curve, [])), default=0)
                protected = [
                    i for i, f in enumerate(fault["fixes"])
                    if f["t"] >= outage["outage_start_t"] - 6 and (
                        f["t"] <= max(last_opportunity + 5, recovery["first_warning_t"] or 0)
                        or f["s_m"] <= end_station + 25)
                ]

            def still_fails(variant):
                result = findings(clean, clean_out, variant, observe([variant])[0])
                if recovery and args.reduce == "missing_warning_after_dropout":
                    if (result["recovery"]["gps_ready_t"] != recovery["gps_ready_t"]
                            or result["recovery"]["clean_warning_opportunities_after_warmup"]
                            != recovery["clean_warning_opportunities_after_warmup"]):
                        return False
                return has_violation(result)

            reduced = minimize_failure(fault, still_fails, args.max_trials, protected)
            write_rows(args.reduced_out, [clean, reduced])
            checks["reduced"] = {"path": str(args.reduced_out), "fixes": len(reduced["fixes"]),
                                 **reduced["minimization"]}
    print(json.dumps(checks, indent=2))
    return int(args.expect_clear and bool(checks["clean"]["violations"] or checks["fault"]["violations"]))


if __name__ == "__main__":
    raise SystemExit(main())
