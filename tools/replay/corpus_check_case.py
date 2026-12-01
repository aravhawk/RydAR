#!/usr/bin/env python3
"""Recheck a two-row clean/fault reproducer with the actual Swift replay."""

import argparse
import json
from pathlib import Path
import subprocess
import tempfile

from corpus_faults import findings
from corpus_replay import OUTLINE_AR, SQLITE_AR, read_rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("replay", type=Path)
    parser.add_argument("input", type=Path)
    parser.add_argument("--expect-clear", action="store_true", help="fail if the case still violates a property")
    parser.add_argument("--arm", default="launch", choices=("launch", "old", "new"))
    parser.add_argument("--sqlite", type=Path)
    parser.add_argument("--rydu", type=Path)
    args = parser.parse_args()
    clean, fault = read_rows(args.input)
    with tempfile.TemporaryDirectory(prefix="drive-corpus-case-") as path:
        output = Path(path) / "output.jsonl"
        command = [str(args.replay.resolve()), "corpus", "--input", str(args.input), "--out", str(output),
                   "--scratch", path, "--arm", args.arm,
                   "--arkansas-legacy", str(SQLITE_AR), "--arkansas-outline", str(OUTLINE_AR)]
        if args.arm != "launch":
            if not (args.sqlite and args.rydu):
                parser.error("selecting old or new requires --sqlite and --rydu")
            command += ["--old", str(args.sqlite), "--rydu", str(args.rydu)]
        subprocess.run(command, check=True, timeout=60)
        clean_out, fault_out = read_rows(output)
    checks = {"clean": findings(clean, clean_out, clean, clean_out),
              "fault": findings(clean, clean_out, fault, fault_out)}
    print(json.dumps(checks, indent=2))
    return int(args.expect_clear and any(check["violations"] for check in checks.values()))


if __name__ == "__main__":
    raise SystemExit(main())
