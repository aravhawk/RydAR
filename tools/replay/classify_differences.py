#!/usr/bin/env python3
"""Classify the drives where old and compact road files spoke differently.

    python3 tools/replay/classify_differences.py <synth_tolX.json> [...]

Every drive in the harness output that is not an identical warning sequence is placed in exactly one
bucket, using only the recorded warnings (fix index, curve id, spoken line).
"""
import collections
import json
import re
import sys

NUM = re.compile(r"\d+")


def kind(old, new):
    oc = [w["curve"] for w in old]
    nc = [w["curve"] for w in new]
    ol = [w["line"] for w in old]
    nl = [w["line"] for w in new]
    if len(old) == len(new) and all(a["line"] == b["line"] and a["curve"] == b["curve"] and abs(a["fix"] - b["fix"]) <= 1 for a, b in zip(old, new)):
        return "same warnings, one fix earlier or later"
    if len(old) == len(new) and oc == nc:
        diffs = [(a, b) for a, b in zip(ol, nl) if a != b]
        if all(NUM.sub("#", a) == NUM.sub("#", b) or (a.split(",")[0].split(" for the next")[0] == b.split(",")[0].split(" for the next")[0]) for a, b in diffs):
            return "same curves, only the spoken distance or limit differs (rounding boundary)"
        return "same curves, different line type (single vs grouped warning)"
    if len(old) == len(new) and ol == nl:
        return "same lines, a different curve of the same group is named"
    if len(new) > len(old) and all(c in nc for c in oc):
        return "compact run speaks one extra warning (second bend of a group)"
    if len(new) < len(old) and all(c in oc for c in nc):
        return "compact run omits one warning (second bend of a group)"
    if sorted(set(oc)) == sorted(set(nc)):
        return "same curves, different number of warnings"
    return "different curve warned"


out = {}
for path in sys.argv[1:]:
    data = json.load(open(path))
    buckets = collections.Counter()
    examples = {}
    for entry in data["differences"]:
        k = kind(entry["old"], entry["new"])
        buckets[k] += 1
        examples.setdefault(k, entry)
    complete = data["differences_total"] == len(data["differences"])
    out[path] = {"drives": data["drives"], "differences_total": data["differences_total"],
                 "listed": len(data["differences"]), "buckets": dict(buckets),
                 "example_per_bucket": {k: {"drive": v["drive"], "old": v["old"], "new": v["new"]} for k, v in examples.items()}}
    print(path, "drives", data["drives"], "not identical", data["differences_total"], "all listed" if complete else "TRUNCATED")
    for k, n in buckets.most_common():
        print(f"  {n:4d}  {k}")
json.dump(out, open("docs/results/ws1-difference-classes.json", "w"), indent=1)
