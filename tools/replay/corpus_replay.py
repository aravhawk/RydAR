#!/usr/bin/env python3
"""Shard real Swift replay, compare exact outputs and report input-fault evidence."""

import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import hashlib
import itertools
import json
import math
import os
from pathlib import Path
import tempfile
import time
import subprocess

from corpus_faults import FAULTS, findings, transform


ROOT = Path(__file__).resolve().parents[2]
SQLITE_AR = ROOT / "ios/RydAR/curves.sqlite"
OUTLINE_AR = ROOT / "ios/RydAR/ArkansasCounties.json"


def write_rows(path, rows):
    with path.open("w") as file:
        for row in rows:
            file.write(json.dumps(row, separators=(",", ":"), allow_nan=False) + "\n")


def read_rows(path):
    with path.open() as file:
        for line in file:
            yield json.loads(line)


def signature(row):
    return (
        row["t"], row["matched"], row["notice"], row["spoken"],
        [member["id"] for member in row["warned"]], row["completed"],
        row["gps_good"], row["gps_status"], row["availability"], row["notices"],
    )


def difference(expected, actual):
    if expected["id"] != actual["id"] or len(expected["fixes"]) != len(actual["fixes"]):
        raise ValueError(f"mismatched replay streams at {expected['id']} / {actual['id']}")
    first = None
    changed = 0
    for i, (a, b) in enumerate(zip(expected["fixes"], actual["fixes"], strict=True)):
        if signature(a) != signature(b):
            changed += 1
            if first is None:
                first = {"fix": i, "expected": a, "actual": b}
    return {"fixes": changed, "first": first}


def launch_check(drive, replay):
    outside = any(f["outline_inside"] is False for f in replay["fixes"] if f["gps_good"])
    inside = any(f["outline_inside"] is True for f in replay["fixes"] if f["gps_good"])
    errors = []
    outside_warnings = 0
    changed = []
    availability = "on"
    last_check, pending_since = -math.inf, None
    checked = 0
    for record in replay["fixes"]:
        t = record["t"]
        if record["gps_good"] and t - last_check >= 2:
            last_check = t
            checked += 1
            within = record["outline_inside"] if availability == "outsideCoverage" else record["outline_inside_margin"]
            if within == (availability == "on"):
                pending_since = None
            elif pending_since is None:
                pending_since = t
            elif t - pending_since >= 6:
                availability = "on" if within else "outsideCoverage"
                changed.append({"t": t, "availability": availability, "confirmed_s": t - pending_since})
                pending_since = None
        if record["gps_good"] and record["availability"] not in (availability, "gpsLost"):
            errors.append({"t": t, "expected": availability, "actual": record["availability"]})
        if record["outline_inside_margin"] is False and record["spoken"]:
            outside_warnings += 1
    transitions = [
        {"t": row["t"], "notice": notice}
        for row in replay["fixes"] for notice in row["notices"]
        if notice in ("enteredCoverage", "leftCoverage")
    ]
    states = set(drive.get("states", [drive["state"]]))
    if "AR" not in states and inside:
        errors.append({"reason": "non-Arkansas route intersects the Arkansas outline"})
    if states == {"AR"} and not inside:
        errors.append({"reason": "Arkansas route has no good fix in coverage"})
    if "AR" in states and len(states) > 1 and not (inside and outside):
        errors.append({"reason": "Arkansas crossing did not exercise both sides"})
    if outside_warnings:
        errors.append({"reason": "curve speech more than the coverage margin outside Arkansas",
                       "warnings": outside_warnings})
    expected_notices = ["enteredCoverage" if row["availability"] == "on" else "leftCoverage" for row in changed]
    if expected_notices != [row["notice"] for row in transitions]:
        errors.append({"reason": "coverage notice sequence differs", "expected": expected_notices})
    for border in drive.get("crossings", []):
        event = "enteredCoverage" if border["to"] == "AR" else "leftCoverage" if border["from"] == "AR" else None
        if event:
            crossing_time = next((f["t"] for f in drive["fixes"] if f["s_m"] >= border["s_m"]), None)
            if crossing_time is None or not any(
                change["notice"] == event and change["t"] >= crossing_time for change in transitions
            ):
                errors.append({"reason": "no expected post-border coverage transition", "event": event,
                               "crossing_t": crossing_time})
    return {"inside": inside, "outside": outside, "checks": checked, "transitions": changed,
            "notice_events": transitions, "errors": errors}


def stable_seed(seed, drive_id, fault):
    return int.from_bytes(hashlib.sha256(f"{seed}:{drive_id}:{fault}".encode()).digest()[:8], "big")


def select_faults(args, drive):
    names = args.fault or FAULTS
    if args.fault_mode == "one":
        return [names[stable_seed(args.seed, drive["id"], "select") % len(names)]]
    return names if args.fault_mode == "all" else ()


def replay(args, binary, arm, label, directory, source):
    output = directory / f"{label}.out.jsonl"
    command = [str(binary), "corpus", "--input", str(source), "--out", str(output),
               "--arm", arm, "--scratch", str(directory / label),
               "--arkansas-legacy", str(args.arkansas), "--arkansas-outline", str(args.outline)]
    if arm != "launch":
        command += ["--old", str(args.sqlite), "--rydu", str(args.rydu)]
    started = time.monotonic()
    log = directory / f"{label}.log"
    with log.open("wb") as stdout:
        subprocess.run(command, stdout=stdout, stderr=subprocess.STDOUT, check=True,
                       timeout=args.timeout, env={**os.environ, "SWIFT_DETERMINISTIC_HASHING": "1"})
    return output, time.monotonic() - started


def batch(args, drives, directory):
    directory.mkdir()
    clean = directory / "clean.jsonl"
    write_rows(clean, drives)
    arms = {"launch": (args.replay, "launch")}
    primary = "launch"
    if not args.launch_only:
        primary = "candidate_sqlite"
        arms |= {"candidate_sqlite": (args.replay, "old"), "candidate_rydu": (args.replay, "new"),
                 "baseline_sqlite": (args.baseline, "old"), "baseline_rydu": (args.baseline, "new")}
    elif args.baseline:
        arms["baseline_launch"] = (args.baseline, "launch")
    outputs = {label: replay(args, *arm, label, directory, clean) for label, arm in arms.items()}
    metrics = {}
    results = []
    pending = []
    for drive, *current in zip(drives, *(read_rows(path) for path, _ in outputs.values()), strict=True):
        for name, run in zip(arms, current, strict=True):
            if run["id"] != drive["id"] or len(run["fixes"]) != len(drive["fixes"]):
                raise ValueError(f"{name} output not aligned with {drive['id']}")
            metrics.setdefault(name, []).append((run["ms"], run["peak_rss_kib"]))
        run = dict(zip(arms, current, strict=True))
        ref = run[primary]
        comparisons = {name: difference(ref, data) for name, data in run.items()
                       if name not in (primary, "launch")}
        if any(diff["fixes"] for diff in comparisons.values()):
            write_rows(directory / f"{drive['id']}.zero-diff.jsonl", [drive])
        result = {
            "id": drive["id"], "state": drive["state"], "states": drive.get("states", [drive["state"]]),
            "scenario": drive.get("scenario"), "km": drive["km"], "fixes": len(drive["fixes"]),
            "source": drive.get("source"), "warnings": sum(bool(row["spoken"]) for row in ref["fixes"]),
            "curves": sorted({curve for row in ref["fixes"] for curve in
                             ([row["matched"]] if row["matched"] else []) + row["completed"]
                             + [member["id"] for member in row["warned"]]}),
            "comparisons": comparisons, "launch": launch_check(drive, run["launch"]), "faults": [],
        }
        results.append(result)
        fault_refs = {"launch": run["launch"]} if args.launch_only else {
            "old": ref, "new": run["candidate_rydu"]
        }
        result["clean"] = {}
        for arm, clean_run in fault_refs.items():
            check = findings(drive, clean_run, drive, clean_run, launch_gate=args.launch_fault_gate)
            result["clean"][arm] = check
            for kind in {issue["kind"] for issue in check["violations"]}:
                case = directory / f"failure-clean_{arm}-{kind}.jsonl"
                if not case.exists():
                    write_rows(case, [drive, drive])
        for name in select_faults(args, drive):
            pending.append((drive, fault_refs, result, name))

    pending_path = directory / "faults.jsonl"
    if pending:
        variants = [transform(drive, name, stable_seed(args.seed, drive["id"], name))
                    for drive, _, _, name in pending]
        write_rows(pending_path, variants)
        for fault_arm in (["launch"] if args.launch_only else ["old", "new"]):
            label = f"fault_{fault_arm}"
            path, elapsed = replay(args, args.replay, fault_arm, label, directory, pending_path)
            outputs[label] = (path, elapsed)
            for (clean_drive, refs, result, name), variant, run in zip(pending, variants, read_rows(path), strict=True):
                metrics.setdefault(label, []).append((run["ms"], run["peak_rss_kib"]))
                check = findings(clean_drive, refs[fault_arm], variant, run, launch_gate=args.launch_fault_gate)
                result["faults"].append({"name": name, "arm": fault_arm, "fixes": len(variant["fixes"]),
                                         "injected": bool(variant["fault"]["changed_fixes"] or
                                                          variant["fault"]["removed_fixes"]), **check})
                for kind in {issue["kind"] for issue in check["violations"]}:
                    case = directory / f"failure-{label}-{kind}.jsonl"
                    if not case.exists():
                        write_rows(case, [clean_drive, variant])
        pending_path.unlink()
    for path, _ in outputs.values():
        path.unlink()
    clean.unlink()
    runs = {name: {"wall_s": wall, "drive_ms": [v[0] for v in metrics[name]],
                   "peak_rss_kib": max((v[1] or 0 for v in metrics[name]), default=0)}
            for name, (_, wall) in outputs.items()}
    return results, runs


def summarize(args, results, runs, elapsed, work):
    all_clean = [check for row in results for check in row["clean"].values()]
    all_faults = [fault for row in results for fault in row["faults"]]
    issues = Counter(error["kind"] for fault in all_faults for error in fault["violations"])
    clean_issues = Counter(error["kind"] for check in all_clean for error in check["violations"])

    def measurements(checks):
        result = Counter()
        for check in checks:
            for key, value in check["metrics"].items():
                if key.startswith(("max_", "clean_max_", "warning_excess_")):
                    result[key] = max(result.get(key, value), value)
                else:
                    result[key] += value
        return result
    diffs = Counter()
    compared = Counter()
    for row in results:
        for arm, diff in row["comparisons"].items():
            diffs[arm] += diff["fixes"]
            compared[arm] += 1
    resources = {}
    for name in sorted({name for stage in runs for name in stage}):
        arm = [stage[name] for stage in runs if name in stage]
        durations = sorted(value for shard in arm for value in shard["drive_ms"])
        resources[name] = {
            "drives": len(durations), "summed_process_wall_s": round(sum(s["wall_s"] for s in arm), 3),
            "max_shard_wall_s": round(max(s["wall_s"] for s in arm), 3),
            "p95_drive_ms": round(durations[math.ceil(0.95 * len(durations)) - 1], 3),
            "max_drive_ms": round(durations[-1], 3),
            "peak_rss_kib": max(s["peak_rss_kib"] for s in arm) or None,
        }
    available_peak = [arm["peak_rss_kib"] for arm in resources.values() if arm["peak_rss_kib"] is not None]
    resource_errors = [arm for arm, metric in resources.items()
                       if (metric["peak_rss_kib"] or 0) > args.max_rss_mib * 1024]
    coverage_errors = sum(len(row["launch"]["errors"]) for row in results)
    recoveries = [f["recovery"] for f in all_faults if f["recovery"] is not None]
    delays = [r["first_warning_delay_s"] for r in recoveries if r["first_warning_delay_s"] is not None]
    ready = [r["gps_ready_delay_s"] for r in recoveries if r["gps_ready_delay_s"] is not None]
    return {
        "mode": "launch-only" if args.launch_only else "national",
        "launch_fault_gate": args.launch_fault_gate,
        "drives": len(results), "states": sorted({s for row in results for s in row["states"]}),
        "km": round(sum(row["km"] for row in results), 3), "fixes": sum(row["fixes"] for row in results),
        "warnings": sum(row["warnings"] for row in results),
        "fault_runs": len(all_faults), "fault_runs_injected": sum(f["injected"] for f in all_faults),
        "fault_fixes": sum(f["fixes"] for f in all_faults),
        "fault_runs_by_name": Counter(f["name"] for f in all_faults),
        "clean_violations": clean_issues, "clean_measurements": measurements(all_clean),
        "fault_violations": issues, "fault_measurements": measurements(all_faults),
        "fault_outages": {"runs": len(recoveries), "gps_reacquired": len(ready),
                          "max_ready_delay_s": max(ready, default=None), "with_warning": len(delays),
                          "median_first_warning_s": sorted(delays)[len(delays) // 2] if delays else None,
                          "max_first_warning_s": max(delays, default=None)},
        "compared_drives": compared, "zero_diff_changed_fixes": diffs,
        "zero_diff": not any(diffs.values()) if diffs else None,
        "launch_coverage_errors": coverage_errors,
        "launch_transitions": sum(len(row["launch"]["transitions"]) for row in results),
        "wall_s": round(elapsed, 3), "peak_rss_kib": max(available_peak, default=None),
        "resource_limits": {"timeout_per_shard_s": args.timeout, "peak_rss_mib": args.max_rss_mib},
        "resource_errors": resource_errors, "resources": resources,
        "reproducers": sorted(str(f.relative_to(work)) for f in work.glob("*/*.jsonl")),
        "pass": not (any(diffs.values()) or clean_issues or issues or coverage_errors or resource_errors),
        "drive_results": results,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--drives", type=Path, required=True)
    parser.add_argument("--replay", type=lambda p: Path(p).resolve(), required=True)
    parser.add_argument("--baseline", type=lambda p: Path(p).resolve())
    parser.add_argument("--sqlite", type=Path)
    parser.add_argument("--rydu", type=Path)
    parser.add_argument("--arkansas", type=Path, default=SQLITE_AR)
    parser.add_argument("--outline", type=Path, default=OUTLINE_AR)
    parser.add_argument("--launch-only", action="store_true")
    parser.add_argument("--fault-mode", choices=("all", "one", "none"), default="all")
    parser.add_argument("--fault", choices=FAULTS, action="append")
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--batch-size", type=int, default=24)
    parser.add_argument("--shard", default="0/1", help="zero-based INDEX/COUNT")
    parser.add_argument("--only", action="append", help="run named drive IDs only")
    parser.add_argument("--timeout", type=int, default=600, help="hard subprocess timeout in seconds")
    parser.add_argument("--max-rss-mib", type=int, default=1536)
    parser.add_argument("--work", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--report-only", action="store_true",
                        help="report property findings without making them the exit status; never bypasses zero-diff")
    parser.add_argument("--launch-fault-gate", action="store_true",
                        help="apply the Arkansas fixture CI fault policy")
    args = parser.parse_args()
    if args.launch_fault_gate and not args.launch_only:
        parser.error("--launch-fault-gate requires --launch-only")
    if not args.launch_only and not (args.sqlite and args.rydu and args.baseline):
        parser.error("national mode requires --sqlite, --rydu and --baseline")
    if min(args.jobs, args.batch_size, args.timeout, args.max_rss_mib) < 1:
        parser.error("jobs, batch size and resource limits must be positive")
    try:
        shard, count = map(int, args.shard.split("/"))
        if not 0 <= shard < count:
            raise ValueError
    except ValueError:
        parser.error("--shard must be zero-based INDEX/COUNT")
    drives = [d for i, d in enumerate(read_rows(args.drives)) if i % count == shard
              and (not args.only or d["id"] in args.only)]
    if not drives or len({d["id"] for d in drives}) != len(drives):
        parser.error("selected shard must contain drives with unique IDs")
    if any(not d["id"] or not all(c.isalnum() or c in "-_" for c in d["id"]) for d in drives):
        parser.error("drive IDs may only contain letters, digits, underscores and hyphens")
    args.work.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="replay-", dir=args.work))
    started = time.monotonic()
    chunks = [drives[i:i + args.batch_size] for i in range(0, len(drives), args.batch_size)]
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        tasks = [pool.submit(batch, args, chunk, work / f"{i:04d}") for i, chunk in enumerate(chunks)]
        data = [task.result() for task in tasks]
    results = list(itertools.chain.from_iterable(batch_results for batch_results, _ in data))
    report = summarize(args, results, [runs for _, runs in data], time.monotonic() - started, work)
    report["work"] = str(work)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(report, indent=2, sort_keys=True, allow_nan=False) + "\n")
    print(json.dumps({key: value for key, value in report.items() if key not in ("drive_results", "reproducers")},
                     sort_keys=True))
    hard_failure = report["zero_diff"] is False or report["launch_coverage_errors"] or report["resource_errors"]
    return int(bool(hard_failure or (not args.report_only and not report["pass"])))


if __name__ == "__main__":
    raise SystemExit(main())
