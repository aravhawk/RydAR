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
from collections import Counter, defaultdict, deque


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
MPH_PER_MPS = 2.23694
EXTRA_CUES_PER_VISIT = 1
REQUIRED_FIXES = 3
MATCH_GAP_SECONDS = 5
SPEED_UNCERTAINTY_CAP_MPS = 0.5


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


def _minimum_lead(fix):
    return max(30, 3 * fix["speed"])


def findings(clean_input, clean_output, fault_input, fault_output, *, launch_gate=False):
    """Check a fault against its clean run, or pass the same pair twice to check the clean run."""
    if clean_input["id"] != fault_input["id"]:
        raise ValueError("clean and fault inputs describe different drives")
    clean_rows = list(_rows(clean_input, clean_output))
    fault_rows = list(_rows(fault_input, fault_output))
    clean_check = clean_input is fault_input and clean_output is fault_output
    meta = fault_input.get("fault", {})
    spans = clean_input.get("curve_spans", {})
    completions = defaultdict(list)
    for _, fix, row in clean_rows:
        for curve in sorted(set(row["completed"])):
            completions[curve].append(fix["s_m"])
    exits = {curve: [span["exit_m"] for span in visits] for curve, visits in spans.items()}

    def passage(curve, station):
        boundaries = exits.get(curve) or completions.get(curve, ())
        visit = bisect_left(boundaries, station)
        past = bool(boundaries) and visit == len(boundaries)
        return (visit - 1 if past else visit), boundaries, past

    def entry(curve, visit):
        visits = spans.get(curve, ())
        return visits[visit]["entry_m"] if visit < len(visits) else None

    reference = {}
    clean_members, clean_after_pass = Counter(), Counter()
    opportunities = {}
    clean_utterances = []
    for _, fix, row in clean_rows:
        if not row["spoken"]:
            continue
        clean_utterances.append(fix)
        speed, _ = _speech(row["spoken"])
        for member in row["warned"]:
            curve = member["id"]
            visit, _, past = passage(curve, fix["s_m"])
            key = (curve, visit)
            (clean_after_pass if past else clean_members)[key] += 1
            if speed is not None:
                reference.setdefault((curve, visit, past), speed)
            entry_m = entry(curve, visit)
            if entry_m is not None and fix["s_m"] < entry_m and (not launch_gate or (
                row["gps_good"] and speed is not None and speed <= member["advisory_mph"]
                and entry_m - fix["s_m"] >= _minimum_lead(fix)
            )):
                opportunities.setdefault(key, (fix["s_m"], entry_m, member["warn_above_mph"], fix["t"]))

    violations = []
    metrics = dict(warnings=0, curve_members=0, speed_compared=0,
                   no_speed_reference=0, physical_pass_checks=0, clean_pass_checks=0,
                   no_pass_reference=0, unverifiable_repeats=0, group_members_route_checked=0,
                   group_members_reach_checked=0, group_members_reach_missing=0, gps_good_fixes=0,
                   higher_than_clean_visit=0, standalone_advisory_checks=0, standalone_advisory_mismatches=0,
                   clean_after_pass=sum(clean_after_pass.values()), after_pass=0, extra_after_pass=0,
                   clean_repeats=sum(max(0, count - 1) for key, count in clean_members.items()
                                     if exits.get(key[0]) or completions.get(key[0])),
                   repeats=0, extra_repeats=0, group_members_exit_short=0, group_members_radial_short=0,
                   group_entry_short=0, group_entry_recued=0, group_entry_excused_low_speed=0,
                   coverage_opportunities=len(opportunities), coverage_covered=0,
                   coverage_excused_gps=0, coverage_excused_low_speed=0,
                   clean_completed=sum(len(row["completed"]) for _, _, row in clean_rows),
                   completed=sum(len(row["completed"]) for _, _, row in fault_rows))
    metrics["clean_warnings"] = sum(bool(row["spoken"]) for _, _, row in clean_rows)

    def flag(kind, i=None, curve=None, **evidence):
        violations.append(dict(kind=kind, fix=i, curve=curve, **evidence))

    warned_passages, after_pass, extra_cues = Counter(), Counter(), Counter()
    pre_entry, covered = set(), set()
    best_cue_lead = {}
    first_cover = {}
    pending_groups = {}
    higher_than_clean_members = set()
    standalone_cues, short_groups = defaultdict(list), []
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
        if row["warned"] and speed is not None:
            tightest = min(row["warned"], key=lambda member: member["advisory_mph"])
            advisory = tightest["advisory_mph"]
            if len(row["warned"]) == 1:
                metrics["standalone_advisory_checks"] += 1
                metrics["standalone_advisory_mismatches"] += speed != advisory
            if speed > advisory:
                flag("speed_above_member_advisory", i, tightest["id"], advisory_mph=advisory, fault_mph=speed)
        if len(row["warned"]) > 1 and reach is None:
            flag("missing_group_range", i, line=row["spoken"])
        group = {}
        for member in row["warned"]:
            metrics["curve_members"] += 1
            curve = member["id"]
            station = fix["s_m"]
            visit, boundaries, past = passage(curve, station)
            key = (curve, visit)
            source = "physical" if curve in exits and exits[curve] else "clean"
            if boundaries:
                metrics[source + "_pass_checks"] += 1
            else:
                metrics["no_pass_reference"] += 1
            if past:
                after_pass[key] += 1
                metrics["after_pass"] += 1
                if launch_gate:
                    flag("warning_after_pass", i, curve, visit=visit, source=source)
                if after_pass[key] > clean_after_pass[key]:
                    metrics["extra_after_pass"] += 1
                    extra_cues[key] += 1
                    if not launch_gate and extra_cues[key] > EXTRA_CUES_PER_VISIT:
                        flag("warning_after_pass", i, curve, visit=visit, station_m=station,
                             passed_m=boundaries[-1], source=source, excess=extra_cues[key], limit=EXTRA_CUES_PER_VISIT)
            else:
                warned_passages[key] += 1
                repeats = warned_passages[key] - 1
                if repeats and boundaries:
                    metrics["repeats"] += 1
                    if warned_passages[key] > max(1, clean_members[key]):
                        metrics["extra_repeats"] += 1
                        extra_cues[key] += 1
                    if not launch_gate and extra_cues[key] > EXTRA_CUES_PER_VISIT:
                        flag("repeat_warning_same_pass", i, curve, visit=visit, source=source,
                             excess=extra_cues[key], limit=EXTRA_CUES_PER_VISIT)
                elif repeats:
                    metrics["unverifiable_repeats"] += 1
            before = reference.get((curve, visit, past))
            if before is None:
                metrics["no_speed_reference"] += 1
            elif speed is not None:
                metrics["speed_compared"] += 1
                if speed > before:
                    metrics["higher_than_clean_visit"] += 1
                    higher_than_clean_members.add(curve)

            entry_m = entry(curve, visit)
            if launch_gate and not past and speed is not None:
                for slower, advisory, exit_m in sorted(pending_groups.get(key, ())):
                    if station <= exit_m and speed > advisory:
                        flag("speed_above_pending_group_member", i, curve, visit=visit,
                             pending_curve=slower, advisory_mph=advisory, fault_mph=speed)
                group[key] = (curve, member["advisory_mph"], boundaries[visit] if boundaries else None)
            if entry_m is not None:
                lead = entry_m - station
                if lead > 0:
                    pre_entry.add(key)
                if gps_good and speed is not None and speed <= member["advisory_mph"]:
                    minimum_lead = _minimum_lead(fix)
                    best_cue_lead.setdefault(key, (lead, minimum_lead))
                    if lead >= minimum_lead:
                        covered.add(key)
                        first_cover.setdefault(key, (fix["s_m"], fix["t"]))
                        if len(row["warned"]) == 1:
                            standalone_cues[key].append(i)
            if len(row["warned"]) < 2 or reach is None:
                continue
            member_reach = member.get("reach_m")
            if member_reach is None:
                metrics["group_members_reach_missing"] += 1
            else:
                metrics["group_members_reach_checked"] += 1
                metrics["group_members_radial_short"] += reach + 0.01 < member_reach
            if entry_m is not None and not past:
                metrics["group_members_route_checked"] += 1
                metrics["group_members_exit_short"] += reach + 0.01 < boundaries[visit] - station
                required = entry_m - station
                if reach < required and not math.isclose(reach, required, rel_tol=0, abs_tol=1e-9):
                    short_groups.append((i, curve, visit, station, entry_m, reach, member["warn_above_mph"]))
        if launch_gate and len(row["warned"]) > 1:
            for key in group:
                pending_groups.setdefault(key, set()).update(
                    evidence for other, evidence in group.items() if other != key and evidence[2] is not None
                )

    stations = [fix["s_m"] for _, fix, _ in fault_rows]
    for i, curve, visit, station, entry_m, reach, warn_above in short_groups:
        metrics["group_entry_short"] += 1
        if any(cue_i > i for cue_i in standalone_cues[(curve, visit)]):
            metrics["group_entry_recued"] += 1
            continue
        start, end = bisect_left(stations, station + reach), bisect_left(stations, entry_m)
        accepted = [f for _, f, row in fault_rows[start:end] if row["gps_good"]]
        if accepted and all(
            max(0, f["speed"] - min(f["sacc"], SPEED_UNCERTAINTY_CAP_MPS)) * MPH_PER_MPS <= warn_above
            for f in accepted
        ):
            metrics["group_entry_excused_low_speed"] += 1
            continue
        flag("group_route_range_short", i, curve, visit=visit, entry_m=entry_m, cue_station_m=station,
             spoken_m=reach, required_m=entry_m - station, accepted_fixes_after_range=len(accepted))

    for suffix, field, width, limit in (("minute", "t", 60, RATE_PER_MINUTE), ("km", "s_m", 1000, RATE_PER_KM)):
        name = "max_warnings_per_" + suffix
        peak = metrics[name] = _max_in_window((f[field] for _, f, _ in utterances), width)
        clean_peak = metrics["clean_" + name] = _max_in_window((f[field] for f in clean_utterances), width)
        excess = metrics["warning_excess_per_" + suffix] = peak - clean_peak
        if launch_gate:
            limit = 8 if suffix == "minute" else RATE_PER_KM
            if peak > limit:
                flag(name, observed=peak, limit=limit)
        elif clean_check and peak > limit:
            flag(name, observed=peak, limit=limit)
        elif not clean_check and excess > 1:
            flag(name, observed=peak, clean_peak=clean_peak, excess=excess, limit=1)

    metrics["coverage_covered"] = sum(key in covered for key in opportunities)
    coverage_excuses = []
    if not clean_check:
        clean_stations = [fix["s_m"] for _, fix, _ in clean_rows]
        outage_fault = meta.get("name") in {*OUTAGES, "accuracy_degradation", "stale_fixes"}
        for (curve, visit), (start, entry_m, warn_above, _) in opportunities.items():
            if (curve, visit) in covered:
                continue
            start_index, entry_index = bisect_left(stations, start), bisect_left(stations, entry_m)
            window = fault_rows[start_index:entry_index]
            accepted = [f for _, f, row in window if row["gps_good"]]
            timely = [f for f in accepted if entry_m - f["s_m"] >= _minimum_lead(f)]
            first_chance = None
            streak, previous_t = 0, -math.inf
            for _, fix, row in window:
                if not row["gps_good"] or entry_m - fix["s_m"] < _minimum_lead(fix):
                    continue
                streak = streak + 1 if fix["t"] - previous_t <= MATCH_GAP_SECONDS else 1
                previous_t = fix["t"]
                if streak >= REQUIRED_FIXES:
                    first_chance = fix
                    break
            clean_count = bisect_left(clean_stations, entry_m) - bisect_left(clean_stations, start)
            lost_gps = not accepted or (outage_fault and len(accepted) < clean_count)
            evidence = dict(curve=curve, visit=visit, clean_cue_m=start, entry_m=entry_m,
                            clean_lead_m=entry_m - start, accepted_fixes=len(accepted),
                            accepted_fixes_before_minimum=len(timely),
                            first_legal_chance_m=first_chance["s_m"] if first_chance else None)
            if lost_gps and first_chance is None:
                metrics["coverage_excused_gps"] += 1
                coverage_excuses.append(evidence)
            elif meta.get("name") == "low_speed_crawl" and all(f["speed"] * MPH_PER_MPS <= warn_above for f in accepted):
                metrics["coverage_excused_low_speed"] += 1
            else:
                fault_lead, minimum_lead = best_cue_lead.get((curve, visit), (None, None))
                flag("missing_curve_visit_coverage", **evidence,
                     fault_lead_m=fault_lead, minimum_fault_lead_m=minimum_lead)

    recovery = None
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
            streak = streak + 1 if last_good is not None and f["t"] - last_good <= MATCH_GAP_SECONDS else 1
            last_good = f["t"]
            if streak >= REQUIRED_FIXES:
                confirmed_at = last_good
                break
        post_gap = []
        for _, fix, row in clean_rows:
            if fix["t"] < end or not row["spoken"]:
                continue
            keys = set()
            for member in row["warned"]:
                curve = member["id"]
                visit, _, _ = passage(curve, fix["s_m"])
                entry_m = entry(curve, visit)
                if entry_m is not None and fix["s_m"] < entry_m:
                    keys.add((curve, visit))
            if keys:
                post_gap.append((fix, keys))
        eligible = [keys for f, keys in post_gap if confirmed_at is not None and f["t"] >= confirmed_at]
        bypassed = sorted({curve for keys in eligible for curve, visit in keys if (curve, visit) not in pre_entry})
        recovery = dict(callback_reacquire_t=meta["reacquire_t"], gps_ready_t=ready["t"] if ready else None,
                        gps_ready_delay_s=ready["t"] - end if ready else None,
                        first_warning_t=warning["t"] if warning else None,
                        first_warning_delay_s=warning["t"] - ready["t"] if warning else None,
                        clean_warnings_during_outage=sum(bool(r["spoken"]) for _, f, r in clean_rows
                                                         if start <= f["t"] < end),
                        clean_warning_opportunities=len(post_gap),
                        clean_warning_opportunities_after_warmup=len(eligible), missing_curves=bypassed)
    report = {"violations": violations, "metrics": metrics, "recovery": recovery,
              "coverage_excuses": coverage_excuses, "higher_than_clean_members": sorted(higher_than_clean_members)}
    if launch_gate:
        report["coverage_lateness"] = [
            {"curve": curve, "visit": visit, "seconds": at - clean_t, "metres": station - start}
            for (curve, visit), (start, _, _, clean_t) in opportunities.items()
            if (cue := first_cover.get((curve, visit))) is not None
            for station, at in [cue] if at > clean_t or station > start
        ]
    return report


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
