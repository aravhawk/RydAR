#!/usr/bin/env python3
"""Fail CI on replay violations not individually documented in the allowlist."""

import argparse
from collections import Counter
import json
from pathlib import Path


def violations(report):
    for drive in report["drive_results"]:
        checks = [(arm, "clean", check) for arm, check in drive["clean"].items()]
        checks += [(fault["arm"], fault["name"], fault) for fault in drive["faults"]]
        for arm, fault, check in checks:
            for issue in check["violations"]:
                yield [drive["id"], arm, fault, issue["kind"], issue["curve"],
                       issue.get("visit"), issue["fix"], issue.get("excess")]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    args = parser.parse_args()
    allowlist = Path(__file__).with_name("drive-corpus-fault-allowlist.json")
    entries = json.loads(allowlist.read_text())
    if any(entry["case"][3] not in {"missing_curve_visit_coverage", "warning_after_pass"}
           or not entry["doc"].startswith("docs/") or "#L" not in entry["doc"] for entry in entries):
        parser.error("allowlist must document an exact coverage or after-pass exception")
    allowed = Counter(tuple(entry["case"]) for entry in entries)
    report = json.loads(args.report.read_text())
    if report["mode"] != "launch-only" or report["launch_fault_gate"] is not True:
        parser.error("expected a launch replay report with the CI fault policy enabled")
    actual = Counter(map(tuple, violations(report)))
    new = actual - allowed
    for case, count in new.items():
        print(f"Unallowlisted fault-gate violation ({count}): {json.dumps(case)}")
    print(f"Fault gate: {sum((actual & allowed).values())} allowlisted, {sum(new.values())} new")
    return int(bool(new))


if __name__ == "__main__":
    raise SystemExit(main())
