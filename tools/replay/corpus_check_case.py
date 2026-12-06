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
            targets = [v for v in checks["fault"]["violations"]
                       if v["kind"] == args.reduce and (not args.curve or v["curve"] == args.curve)]

            if not targets:
                parser.error("selected violation did not reproduce")
            visits = {(v["curve"], v.get("visit")) for v in targets}
            windows = [(v["clean_cue_m"], v["entry_m"]) for v in targets if "clean_cue_m" in v]
            protected = [i for i, f in enumerate(fault["fixes"])
                         if any(start <= f["s_m"] < end for start, end in windows)]

            def still_fails(variant):
                result = findings(clean, clean_out, variant, observe([variant])[0])
                return any(v["kind"] == args.reduce and (v["curve"], v.get("visit")) in visits
                           for v in result["violations"])

            reduced = minimize_failure(fault, still_fails, args.max_trials, protected)
            write_rows(args.reduced_out, [clean, reduced])
            checks["reduced"] = {"path": str(args.reduced_out), "fixes": len(reduced["fixes"]),
                                 **reduced["minimization"]}
    print(json.dumps(checks, indent=2))
    return int(args.expect_clear and bool(checks["clean"]["violations"] or checks["fault"]["violations"]))


if __name__ == "__main__":
    raise SystemExit(main())
