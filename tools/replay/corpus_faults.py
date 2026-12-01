"""Seeded input-only replay faults and safety checks for the real Swift engine.

The corpus is nominally 1 Hz. Fix t is callback time, t - age is the capture
time, and s_m is ground-truth route station (never perturbed). Optional route
truth is curve_spans: {curve_id: [{entry_m, exit_m}, ...]} in drive order.
"""

import copy
import math
import random
import re
from bisect import bisect_left
from collections import defaultdict, deque


GPS_JITTER = {"gps_jitter_3m": 3, "gps_jitter_8m": 8, "gps_jitter_15m": 15}
OUTAGES = {"dropout_5s": 5, "dropout_30s": 30, "dropout_180s": 180, "tunnel": 30}
FAULTS = (
    *GPS_JITTER, "accuracy_degradation", *OUTAGES, "stale_fixes",
    "duplicate_fixes", "out_of_order_timestamps", "teleport_outliers",
    "stationary_heading_noise", "low_speed_crawl", "very_high_speed",
    "heading_flips", "timestamp_jitter", "low_frequency_0_5hz",
    "background_distance_filtered",
)

# Stress-report screens, not product promises: more than a cue per 2 seconds
# sustained over a minute, or per ~83 m over a kilometre, merits inspection.
RATE_PER_MINUTE = 30
RATE_PER_KM = 12
METERS_PER_DEGREE = 111_320
MILE_M = 1609.344


def _offset(fix, east, north):
    scale = max(1, METERS_PER_DEGREE * math.cos(math.radians(fix["lat"])))
    fix["lon"] = (fix["lon"] + east / scale + 180) % 360 - 180
    fix["lat"] = min(90, max(-90, fix["lat"] + north / METERS_PER_DEGREE))


def transform(drive, name, seed):
    """Return an independent drive and JSON-serializable fault provenance."""
    if name not in FAULTS:
        raise ValueError(f"unknown corpus fault: {name}")
    result = copy.deepcopy(drive)
    rng = random.Random(seed)
    original = drive["fixes"]
    fixes = result["fixes"]
    changed, removed = [], []
    meta = {"name": name, "seed": seed, "changed_fixes": changed, "removed_fixes": removed}
    result["fault"] = meta
    if not fixes:
        return result

    warmup = min(3, len(fixes) - 1)
    anchor = rng.randrange(warmup, len(fixes))
    if name in OUTAGES:
        seconds = OUTAGES[name]
        candidates = [i for i in range(warmup, len(fixes)) if fixes[i]["t"] + seconds <= fixes[-1]["t"]]
        anchor = rng.choice(candidates) if candidates else warmup
        start = fixes[anchor]["t"]
        end = start + seconds
        removed.extend(i for i in range(anchor, len(fixes)) if fixes[i]["t"] < end)
        reacquire = removed[-1] + 1
        meta.update(outage_start_t=start, outage_end_t=end,
                    reacquire_t=fixes[reacquire]["t"] if reacquire < len(fixes) else None)
        if name == "tunnel" and reacquire < len(fixes):
            # The skipped stations cause a real advance; add a single 60 m
            # reacquisition error to distinguish it from an ordinary outage.
            angle = rng.uniform(0, math.tau)
            _offset(fixes[reacquire], 60 * math.cos(angle), 60 * math.sin(angle))
            changed.append(reacquire)
    elif name in {"low_frequency_0_5hz", "background_distance_filtered"}:
        last_kept = fixes[0]
        for i, fix in enumerate(fixes[1:], 1):
            keep = (fix["t"] >= last_kept["t"] + 2 if name == "low_frequency_0_5hz"
                    else fix["s_m"] >= last_kept["s_m"] + 50)
            if keep:
                last_kept = fix
            else:
                removed.append(i)
    else:
        if name == "duplicate_fixes" and len(fixes) > 1:
            anchor = max(1, anchor)
        if name == "out_of_order_timestamps" and len(fixes) > 1:
            anchor = min(anchor, len(fixes) - 2)
        window = range(anchor, bisect_left([f["t"] for f in fixes], fixes[anchor]["t"] + 10))
        if name in GPS_JITTER or name == "timestamp_jitter":
            window = range(len(fixes))
        for i in window:
            fix = fixes[i]
            if name in GPS_JITTER:
                sigma = GPS_JITTER[name]
                _offset(fix, rng.gauss(0, sigma), rng.gauss(0, sigma))
            elif name == "accuracy_degradation":
                fix.update(hacc=65.0, sacc=8.0)
            elif name == "stale_fixes":
                fix["age"] = 8.0
            elif name == "duplicate_fixes" and i > 0:
                previous = original[anchor - 1]
                for field in ("lat", "lon", "speed", "course", "hacc", "sacc"):
                    fix[field] = previous[field]
                fix["age"] = fix["t"] - previous["t"] + previous["age"]
            elif name == "out_of_order_timestamps" and i == anchor + 1:
                # This fix arrives in order, but was captured before the
                # previous one. It is fresh at nominal 1 Hz.
                previous = original[i - 1]
                fix["age"] = fix["t"] - previous["t"] + previous["age"] + 0.25
            elif name == "teleport_outliers" and i == anchor:
                angle = rng.uniform(0, math.tau)
                _offset(fix, 1000 * math.cos(angle), 1000 * math.sin(angle))
            elif name == "stationary_heading_noise":
                fix.update(speed=0.0, course=rng.uniform(0, 360))
            elif name == "low_speed_crawl":
                fix["speed"] = 1.5
            elif name == "very_high_speed":
                fix["speed"] = 60.0
            elif name == "heading_flips":
                fix["course"] = (fix["course"] + 180) % 360
            elif name == "timestamp_jitter":
                gaps = [0.25]
                if i:
                    gaps.append((fix["t"] - original[i - 1]["t"]) / 3)
                if i + 1 < len(fixes):
                    gaps.append((original[i + 1]["t"] - fix["t"]) / 3)
                bound = max(0, min(gaps))
                fix["t"] += rng.uniform(max(-bound, -fix["t"]), bound)
            if fix != original[i]:
                changed.append(i)
    if removed:
        dropped = set(removed)
        result["fixes"] = [fix for i, fix in enumerate(fixes) if i not in dropped]
    return result


def _rows(drive, output):
    if output["id"] != drive["id"] or len(output["fixes"]) != len(drive["fixes"]):
        raise ValueError(f"replay output not aligned with drive {drive['id']}")
    for i, (fix, row) in enumerate(zip(drive["fixes"], output["fixes"])):
        if not math.isclose(row["t"], fix["t"], rel_tol=0, abs_tol=1e-6):
            raise ValueError(f"replay output not aligned with {drive['id']} fix {i}")
        yield i, fix, row


def _speech(line):
    speed = re.search(r"\b(\d+) mph\b", line)
    group = re.search(r"\bnext (.+?), keep", line)
    reach = None
    if group:
        phrase = group[1]
        reach = {"quarter mile": MILE_M / 4, "half mile": MILE_M / 2, "mile": MILE_M,
                 "kilometer": 1000}.get(phrase)
        if reach is None:
            distance = re.fullmatch(r"(\d+(?:\.\d+)?) (feet|miles|meters|kilometers)", phrase)
            if distance:
                reach = float(distance[1]) * {"feet": 0.3048, "miles": MILE_M,
                                              "meters": 1, "kilometers": 1000}[distance[2]]
    return (int(speed[1]) if speed else None), reach


def _max_in_window(values, width):
    window = deque()
    peak = 0
    for value in values:
        while window and value - window[0] >= width:
            window.popleft()
        window.append(value)
        peak = max(peak, len(window))
    return peak


def findings(clean_input, clean_output, fault_input, fault_output):
    """Return violations, evidence counts, and (when injected) outage recovery."""
    if clean_input["id"] != fault_input["id"]:
        raise ValueError("clean and fault inputs describe different drives")
    clean_rows = list(_rows(clean_input, clean_output))
    fault_rows = list(_rows(fault_input, fault_output))
    spans = clean_input.get("curve_spans", {})
    completions = defaultdict(list)
    for _, fix, row in clean_rows:
        for curve in sorted(set(row["completed"])):
            completions[curve].append(fix["s_m"])
    exits = {curve: [span["exit_m"] for span in visits] for curve, visits in spans.items()}

    def passage(curve, station):
        boundaries = exits.get(curve) or completions.get(curve, ())
        return bisect_left(boundaries, station), boundaries

    reference = {}
    for _, fix, row in clean_rows:
        if not row["spoken"]:
            continue
        speed, _ = _speech(row["spoken"])
        for member in row["warned"]:
            if speed is None:
                continue
            curve = member["id"]
            visit, _ = passage(curve, fix["s_m"])
            reference.setdefault((curve, visit), speed)

    violations = []
    metrics = dict(warnings=0, curve_members=0, speed_compared=0,
                   no_speed_reference=0, physical_pass_checks=0, clean_pass_checks=0,
                   no_pass_reference=0, unverifiable_repeats=0, group_members_route_checked=0,
                   group_members_reach_checked=0, group_members_reach_missing=0, gps_good_fixes=0,
                   clean_completed=sum(len(row["completed"]) for _, _, row in clean_rows),
                   completed=sum(len(row["completed"]) for _, _, row in fault_rows))
    metrics["clean_warnings"] = sum(bool(row["spoken"]) for _, _, row in clean_rows)

    def flag(kind, i=None, curve=None, **evidence):
        violations.append(dict(kind=kind, fix=i, curve=curve, **evidence))

    warned_passages = set()
    utterances = []
    for i, fix, row in fault_rows:
        speed, reach = _speech(row["spoken"]) if row["spoken"] else (None, None)
        gps_good = row["gps_good"]
        if gps_good:
            metrics["gps_good_fixes"] += 1
        invalid_input = not (-1 <= fix["age"] <= 3 and 0 <= fix["hacc"] <= 30 and
                             fix["speed"] >= 0 and fix["sacc"] >= 0 and 0 <= fix["course"] <= 360)
        if gps_good != (not invalid_input):
            flag("invalid_fix_accepted" if invalid_input else "valid_fix_rejected", i)
        if (not gps_good or invalid_input) and (row["spoken"] or row["warned"] or row["completed"]):
            flag("action_without_gps", i, spoken=row["spoken"], completed=row["completed"])
        if not row["spoken"]:
            if row["warned"]:
                flag("members_without_speech", i)
            continue

        utterances.append((i, fix, row))
        metrics["warnings"] += 1
        if row["warned"] and speed is None:
            flag("missing_spoken_speed", i, line=row["spoken"])
        if len(row["warned"]) > 1 and reach is None:
            flag("missing_group_range", i, line=row["spoken"])
        for member in row["warned"]:
            metrics["curve_members"] += 1
            curve = member["id"]
            station = fix["s_m"]
            visit, boundaries = passage(curve, station)
            key = (curve, visit)
            source = "physical" if curve in exits and exits[curve] else "clean"
            if boundaries:
                metrics[source + "_pass_checks"] += 1
                if visit == len(boundaries):
                    flag("warning_after_pass", i, curve, station_m=station,
                         passed_m=boundaries[-1], source=source)
            else:
                metrics["no_pass_reference"] += 1
            if key in warned_passages:
                if boundaries:
                    flag("repeat_warning_same_pass", i, curve, visit=visit, source=source)
                else:
                    metrics["unverifiable_repeats"] += 1
            warned_passages.add(key)

            before = reference.get(key)
            if before is None:
                metrics["no_speed_reference"] += 1
            elif speed is not None:
                metrics["speed_compared"] += 1
                if speed > before:
                    flag("higher_speed", i, curve, clean_mph=before, fault_mph=speed)
            member_mph = member.get("advisory_mph")
            if member_mph is not None and speed is not None and speed > member_mph:
                flag("speed_above_member_advisory", i, curve, advisory_mph=member_mph, fault_mph=speed)

            if len(row["warned"]) < 2 or reach is None:
                continue
            member_reach = member.get("reach_m")
            if member_reach is None:
                metrics["group_members_reach_missing"] += 1
            else:
                metrics["group_members_reach_checked"] += 1
                if reach + 0.01 < member_reach:
                    flag("group_range_short", i, curve, spoken_m=reach, required_m=member_reach)
            if source == "physical" and visit < len(boundaries):
                metrics["group_members_route_checked"] += 1
                required = boundaries[visit] - station
                if reach + 0.01 < required:
                    flag("group_route_range_short", i, curve, spoken_m=reach, required_m=required)

    metrics["max_warnings_per_minute"] = _max_in_window((f["t"] for _, f, _ in utterances), 60)
    metrics["max_warnings_per_km"] = _max_in_window((f["s_m"] for _, f, _ in utterances), 1000)
    for name, limit in (("max_warnings_per_minute", RATE_PER_MINUTE), ("max_warnings_per_km", RATE_PER_KM)):
        if metrics[name] > limit:
            flag(name, observed=metrics[name], limit=limit)

    recovery = None
    meta = fault_input.get("fault", {})
    if "outage_end_t" in meta:
        start = meta["outage_start_t"]
        end = meta["outage_end_t"]
        ready = next((f for _, f, r in fault_rows if f["t"] >= end and r["gps_good"]), None)
        rejected = {issue["fix"] for issue in violations}
        warning = next((f for i, f, r in utterances
                        if ready and f["t"] >= ready["t"] and r["gps_good"] and i not in rejected), None)
        confirmed_at = None
        streak, last_good = 0, None
        for _, f, row in fault_rows:
            if f["t"] < end:
                continue
            if not row["gps_good"]:
                streak, last_good = 0, None
                continue
            streak = streak + 1 if last_good is not None and f["t"] - last_good <= 5 else 1
            last_good = f["t"]
            if streak >= 3:
                confirmed_at = last_good
                break
        opportunities = [(f, r) for _, f, r in clean_rows if f["t"] >= end and r["spoken"]]
        eligible = [(f, r) for f, r in opportunities if confirmed_at is not None and f["t"] >= confirmed_at]
        bypassed = sorted({member["id"] for f, r in eligible for member in r["warned"]
                           if (member["id"], passage(member["id"], f["s_m"])[0]) not in warned_passages})
        recovery = dict(callback_reacquire_t=meta["reacquire_t"], gps_ready_t=ready["t"] if ready else None,
                        gps_ready_delay_s=ready["t"] - end if ready else None,
                        first_warning_t=warning["t"] if warning else None,
                        first_warning_delay_s=warning["t"] - ready["t"] if warning else None,
                        clean_warnings_during_outage=sum(bool(r["spoken"]) for _, f, r in clean_rows
                                                         if start <= f["t"] < end),
                        clean_warning_opportunities=len(opportunities),
                        clean_warning_opportunities_after_warmup=len(eligible), missing_curves=bypassed)
        for curve in bypassed:
            flag("missing_warning_after_dropout", curve=curve)
    return {"violations": violations, "metrics": metrics, "recovery": recovery}


def minimize_failure(drive, still_fails, max_trials=40, protected=()):
    """Delta-debug fix deletions while an identical failure signature survives.

    The callback replays a candidate against the original clean oracle and
    returns true only for the selected violation (for example kind and curve).
    Absolute times/stations, protected fix indices and fault metadata are retained.
    Returns a bounded reproducer, not a guarantee of global minimality.
    """
    fixes = drive["fixes"]
    required = set(protected)
    kept = [i for i in range(len(fixes)) if i not in required]
    partitions, trials = 2, 0
    while len(kept) > 1 and trials < max_trials:
        size = math.ceil(len(kept) / partitions)
        for start in range(0, len(kept), size):
            candidate = kept[:start] + kept[start + size:]
            trials += 1
            if still_fails({**drive, "fixes": [fixes[i] for i in sorted(required.union(candidate))]}):
                kept = candidate
                partitions = max(2, partitions - 1)
                break
            if trials == max_trials:
                break
        else:
            if partitions >= len(kept):
                break
            partitions = min(len(kept), partitions * 2)
    retained = sorted(required.union(kept))
    return {**drive, "fixes": [fixes[i] for i in retained],
            "minimization": {"source_fixes": len(fixes), "retained_fix_indices": retained, "trials": trials}}
