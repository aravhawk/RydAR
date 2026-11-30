#!/usr/bin/env python3
"""Reads an .xcresult summary (xcresulttool get test-results summary --compact) and the xcodebuild log,
and writes one small JSON record: counts, simulator, OS, wall time, RYDU-MEASURE and RYDAR-PERF lines.

  summarize_xcresult.py --id small-ios18 --summary build/summary.json --log build/xcodebuild.log --out build/matrix-small-ios18.json
"""
import argparse
import json
import re
from pathlib import Path


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--id", required=True)
    parser.add_argument("--summary", required=True)
    parser.add_argument("--log", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--extra", default="", help="free text, e.g. the runtime line")
    args = parser.parse_args()

    record = {"id": args.id, "extra": args.extra}
    summary = Path(args.summary)
    if summary.exists() and summary.stat().st_size:
        data = json.loads(summary.read_text())
        device = (data.get("devicesAndConfigurations") or [{}])[0].get("device", {})
        record.update({
            "result": data.get("result"),
            "total": data.get("totalTestCount"),
            "passed": data.get("passedTests"),
            "failed": data.get("failedTests"),
            "skipped": data.get("skippedTests"),
            "expected_failures": data.get("expectedFailures"),
            "device": device.get("deviceName"),
            "os": device.get("osVersion"),
            "os_build": device.get("osBuildNumber"),
            "arch": device.get("architecture"),
            "wall_seconds": round(data.get("finishTime", 0) - data.get("startTime", 0), 1),
            "failures": [f.get("testName") or str(f) for f in data.get("testFailures", [])][:30],
        })
    log = Path(args.log).read_text(errors="replace") if Path(args.log).exists() else ""
    executed = re.findall(r"Executed (\d+) tests?, with (\d+) failures? \((\d+) unexpected\) in ([\d.]+)", log)
    if executed:
        count, failures, unexpected, seconds = executed[-1]
        record["xctest_executed"] = int(count)
        record["xctest_unexpected_failures"] = int(unexpected)
        record["xctest_seconds"] = float(seconds)
    record["measure_lines"] = sorted(set(re.findall(r"RYDU-MEASURE[^\n]*", log)))[:40]
    record["perf_lines"] = sorted(set(re.findall(r"RYDAR-PERF[^\n]*", log)))[:40]
    record["skipped_tests"] = sorted(set(re.findall(r"Test Case '([^']+)' skipped", log)))[:40]
    Path(args.out).write_text(json.dumps(record, indent=2) + "\n")
    print(json.dumps(record, indent=2))


if __name__ == "__main__":
    main()
