import json, re, sys, collections

def load(path):
    runs = collections.defaultdict(list)
    for line in open(path):
        r = json.loads(line)
        runs[(r["drive"], r["store"])].append(r)
    return runs

def speed(line):
    return int(re.search(r"(\d+) mph", line).group(1))

def heard(line):
    m = re.search(r"next (.+?), keep", line)
    if not m: return None
    p = m.group(1)
    if p == "quarter mile": return 402.336
    if p == "half mile": return 804.672
    if p == "mile": return 1609.344
    n = re.match(r"([\d.]+) (feet|miles)", p)
    return float(n.group(1)) * (0.3048 if n.group(2) == "feet" else 1609.344)

a, b = load(sys.argv[1]), load(sys.argv[2])
counts = collections.Counter()
examples = collections.defaultdict(list)
for key in sorted(set(a) | set(b)):
    wa, wb = a.get(key, []), b.get(key, [])
    if [(w["fix"], w["line"], w["curves"]) for w in wa] == [(w["fix"], w["line"], w["curves"]) for w in wb]:
        counts["identical_runs"] += 1
        continue
    counts["differing_runs"] += 1
    first_b = {}
    for w in wb:
        for c in w["curves"]:
            first_b.setdefault(c, w)
    seen = set()
    for w in wa:
        for c in w["curves"]:
            if c in seen: continue
            seen.add(c)
            v = first_b.get(c)
            if v is None: kind = "BAD_removed"
            elif v["fix"] > w["fix"]: kind = "BAD_later"
            elif speed(v["line"]) > speed(w["line"]): kind = "BAD_higher_speed"
            elif v["fix"] < w["fix"]: kind = "ok_earlier"
            elif v["line"] == w["line"]: kind = "same"
            else:
                ha, hb = heard(w["line"]), heard(v["line"])
                if ha is not None and hb is not None and hb < ha: kind = "BAD_shorter_range"
                elif ha is not None and hb is not None and hb > ha: kind = "ok_longer_range"
                elif speed(v["line"]) < speed(w["line"]): kind = "ok_lower_speed"
                else: kind = "ok_other_wording"
            counts[kind] += 1
            if len(examples[kind]) < 4:
                examples[kind].append({"run": key, "curve": c, "before": [w["fix"], w["line"]], "after": [v["fix"], v["line"]] if v else None})
    for c, v in first_b.items():
        if c not in seen:
            counts["ok_added"] += 1
            if len(examples["ok_added"]) < 4:
                examples["ok_added"].append({"run": key, "curve": c, "after": [v["fix"], v["line"]]})
    if len(wb) != len(wa):
        counts["utterance_count_changed"] += 1
print(json.dumps({"counts": counts, "examples": examples}, indent=1, default=list))
