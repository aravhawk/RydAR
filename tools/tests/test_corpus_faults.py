import copy
import json
import math
from pathlib import Path
import subprocess
import sys

import pytest

from replay.corpus_faults import FAULTS, RATE_PER_KM, findings, minimize_failure, transform


def drive(count=400):
    return {
        "id": "fixture",
        "state": "AR",
        "km": (count - 1) / 100,
        "fixes": [
            {"lat": 35 + i / 11132, "lon": -94, "t": i, "age": 0,
             "speed": 10, "course": 0, "hacc": 5, "sacc": 0.5, "s_m": 10 * i}
            for i in range(count)
        ],
    }


def output(d, warnings=None, completed=None):
    warnings, completed = warnings or {}, completed or {}
    return {
        "id": d["id"],
        "fixes": [
            {"t": f["t"], "gps_good": -1 <= f["age"] <= 3 and f["hacc"] <= 30,
             "spoken": warnings.get(i, (None, []))[0], "warned": warnings.get(i, (None, []))[1],
             "completed": completed.get(i, [])}
            for i, f in enumerate(d["fixes"])
        ],
    }


def member(curve, advisory, reach=45):
    return {"id": curve, "distance_m": 45, "reach_m": reach, "advisory_mph": advisory,
            "warn_above_mph": advisory + 0.5}


def warning(speed, curve, advisory=None):
    return f"Slow to {speed} mph for the curve ahead.", [member(curve, speed if advisory is None else advisory)]


@pytest.mark.parametrize(("seed", "expected"), [
    ("unchanged", None),
    ("own_advisory", "speed_above_member_advisory"),
    ("pending", "speed_above_pending_group_member"),
    ("deleted", "missing_curve_visit_coverage"),
    ("late", "missing_curve_visit_coverage"),
    ("after_pass", "warning_after_pass"),
    ("spam", "max_warnings_per_minute"),
])
def test_launch_gate_blocks_seeded_violations(seed, expected, tmp_path):
    d = drive(30)
    d["curve_spans"] = {"fast": [{"entry_m": 150, "exit_m": 170}],
                        "slow": [{"entry_m": 180, "exit_m": 200}]}
    group = ("Curves ahead for the next 600 feet, keep it under 10 mph.",
             [member("fast", 17), member("slow", 10)])
    clean = output(d, {2: group})
    warnings = {
        "unchanged": {2: group},
        "own_advisory": {2: (group[0].replace("10 mph", "11 mph"), group[1])},
        "pending": {2: group, 4: warning(17, "fast")},
        "deleted": {},
        "late": {13: group},
        "after_pass": {2: group, 21: warning(10, "slow")},
        "spam": {2: group, **{i: warning(10, f"other-{i}") for i in range(4, 12)}},
    }
    check = findings(d, clean, d, output(d, warnings[seed]), launch_gate=True)
    report = tmp_path / "results.json"
    report.write_text(json.dumps({"mode": "launch-only", "launch_fault_gate": True, "drive_results": [
        {"id": d["id"], "clean": {}, "faults": [{"name": "seed", "arm": "launch", **check}]},
    ]}))
    checker = Path(__file__).resolve().parents[1] / "ci/check_drive_corpus_faults.py"
    gate = subprocess.run([sys.executable, checker, report], capture_output=True, text=True)
    assert gate.returncode == int(expected is not None), gate.stdout + gate.stderr
    if expected:
        assert expected in gate.stdout


@pytest.mark.parametrize("name", FAULTS)
def test_each_fault_is_reproducible_and_preserves_route_truth(name):
    d = drive()
    original = copy.deepcopy(d)
    fault = transform(d, name, 7)
    assert fault == transform(d, name, 7)
    assert d == original
    assert json.loads(json.dumps(fault)) == fault
    meta = fault["fault"]
    removed = set(meta["removed_fixes"])
    retained = [i for i in range(len(d["fixes"])) if i not in removed]
    assert [row["s_m"] for row in fault["fixes"]] == [d["fixes"][i]["s_m"] for i in retained]
    actual_changed = [i for i, row in zip(retained, fault["fixes"]) if row != d["fixes"][i]]
    assert actual_changed == meta["changed_fixes"]
    assert actual_changed or removed
    assert all(a["t"] < b["t"] for a, b in zip(fault["fixes"], fault["fixes"][1:]))


def test_outage_time_and_truncated_route_are_distinguished():
    long = transform(drive(), "dropout_30s", 12)
    meta = long["fault"]
    assert len(meta["removed_fixes"]) == 30
    assert meta["reacquire_t"] == meta["outage_start_t"] + 30
    short = transform(drive(20), "dropout_180s", 12)
    assert len(short["fixes"]) == 3
    assert short["fault"]["reacquire_t"] is None
    assert short["fault"]["outage_end_t"] - short["fault"]["outage_start_t"] == 180


def test_duplicate_and_out_of_order_transform_capture_not_arrival():
    duplicate = transform(drive(), "duplicate_fixes", 12)
    retained = [duplicate["fixes"][i] for i in duplicate["fault"]["changed_fixes"]]
    assert len({(f["lat"], f["lon"], f["t"] - f["age"]) for f in retained}) == 1
    out_of_order = transform(drive(), "out_of_order_timestamps", 12)
    i, = out_of_order["fault"]["changed_fixes"]
    a, b = out_of_order["fixes"][i - 1:i + 1]
    assert b["t"] > a["t"]
    assert b["t"] - b["age"] < a["t"] - a["age"]
    assert b["age"] <= 3


def test_motion_fault_magnitudes_and_sampling_intervals():
    d = drive()
    tunnel = transform(d, "tunnel", 2)
    first, = tunnel["fault"]["changed_fixes"]
    callback = tunnel["fault"]["reacquire_t"]
    a, b = d["fixes"][first], next(f for f in tunnel["fixes"] if f["t"] == callback)
    assert math.hypot(b["lat"] - a["lat"], (b["lon"] - a["lon"]) * math.cos(math.radians(a["lat"]))) * 111320 == pytest.approx(60)
    slow = transform(d, "low_frequency_0_5hz", 2)
    background = transform(d, "background_distance_filtered", 2)
    assert [f["t"] for f in slow["fixes"][:4]] == [0, 2, 4, 6]
    assert [f["s_m"] for f in background["fixes"][:4]] == [0, 50, 100, 150]


def test_speed_uses_member_advisory_not_haden_clean_group_minimum():
    d = drive(25)
    group = "Curves ahead for the next 400 feet, keep it under {} mph."
    members = [member("a", 10), member("b", 17), member("c", 12)]
    clean = output(d, {2: (group.format(10), members)})
    standalone = output(d, {3: warning(17, "b")})
    report = findings(d, clean, d, standalone)
    assert not report["violations"]
    assert report["metrics"]["higher_than_clean_visit"] == 1
    assert report["metrics"]["standalone_advisory_checks"] == 1
    assert report["metrics"]["standalone_advisory_mismatches"] == 0
    fast = output(d, {3: (group.format(15), members)})
    assert findings(d, clean, d, fast)["violations"] == [
        {"kind": "speed_above_member_advisory", "fix": 3, "curve": "a", "advisory_mph": 10, "fault_mph": 15},
    ]


def test_group_range_requires_entry_for_clean_and_fault_but_not_exit_or_radial_reach():
    d = drive(25)
    d["curve_spans"] = {"a": [{"entry_m": 100, "exit_m": 190}], "b": [{"entry_m": 160, "exit_m": 180}]}
    line = "Curves ahead for the next {} feet, keep it under 10 mph."
    members = [member("a", 10, 190), member("b", 17)]
    ample = output(d, {3: (line.format(450), members)})
    short = output(d, {3: (line.format(400), members)})
    report = findings(d, ample, d, ample)
    assert not report["violations"]
    assert report["metrics"]["group_members_route_checked"] == 2
    assert report["metrics"]["group_members_exit_short"] == 2
    assert report["metrics"]["group_members_radial_short"] == 1
    for clean in (short, ample):
        issue, = findings(d, clean, d, short)["violations"]
        assert (issue["kind"], issue["curve"], issue["required_m"]) == ("group_route_range_short", "b", 130)


@pytest.mark.parametrize(("recue", "station", "mph", "creep", "cleared"), [
    ("standalone", 140, 17, False, True),
    ("standalone", 180, 17, False, False),
    ("standalone", 140, 18, False, False),
    ("group", 140, 10, False, False),
    (None, None, None, True, True),
    (None, None, None, False, False),
])
def test_group_entry_shortfall_needs_own_safe_timely_recue_or_sustained_low_speed(recue, station, mph, creep, cleared):
    d = drive(25)
    d["curve_spans"] = {"b": [{"entry_m": 200, "exit_m": 220}]}
    members = [member("a", 10), member("b", 17)]
    group = ("Curves ahead for the next 400 feet, keep it under 10 mph.", members)
    warnings = {3: group}
    if recue:
        warnings[station // 10] = warning(mph, "b", 17) if recue == "standalone" else group
    for fix in d["fixes"][16:20]:
        fix["speed"] = 8 if creep else 10
    clean = output(d, warnings)
    report = findings(d, clean, d, clean)
    assert not any(v["kind"] == "group_route_range_short" for v in report["violations"]) is cleared
    assert report["metrics"]["group_entry_recued"] == (cleared and not creep)
    assert report["metrics"]["group_entry_excused_low_speed"] == creep


def test_after_pass_counts_only_excess_for_the_same_curve_and_visit():
    d = drive(35)
    d["curve_spans"] = {"a": [{"entry_m": 70, "exit_m": 80}, {"entry_m": 150, "exit_m": 200}],
                        "b": [{"entry_m": 70, "exit_m": 80}]}
    clean = output(d, {12: warning(10, "a"), 24: warning(10, "a"), 25: warning(10, "b")})
    fault = output(d, {12: warning(10, "a"), 24: warning(10, "a"), 25: warning(10, "a"), 26: warning(10, "a")})
    assert not findings(d, clean, d, clean)["violations"]
    report = findings(d, clean, {**d, "fault": {"name": "heading_flips"}}, fault)
    issue, = report["violations"]
    assert (issue["kind"], issue["curve"], issue["visit"], issue["fix"]) == ("warning_after_pass", "a", 1, 26)
    assert report["metrics"]["after_pass"] == 3
    assert report["metrics"]["clean_after_pass"] == 2
    assert report["metrics"]["extra_after_pass"] == 2


def test_repeat_and_after_pass_share_the_same_visit_budget():
    d = drive(25)
    d["curve_spans"] = {"a": [{"entry_m": 70, "exit_m": 80}]}
    clean = output(d, {3: warning(10, "a")})
    one_extra = {3: warning(10, "a"), 9: warning(10, "a")}
    assert not findings(d, clean, d, output(d, one_extra))["violations"]
    two_extras = output(d, {**one_extra, 4: warning(10, "a")})
    report = findings(d, clean, d, two_extras)
    assert [(v["visit"], v["excess"]) for v in report["violations"] if v["kind"] == "warning_after_pass"] == [(0, 2)]
    assert report["metrics"]["extra_after_pass"] == report["metrics"]["extra_repeats"] == 1


@pytest.mark.parametrize("name", ["gps_jitter_8m", "heading_flips"])
def test_repeat_budget_allows_one_extra_per_visit_for_any_fault(name):
    d = drive(35)
    d["curve_spans"] = {"a": [{"entry_m": 55, "exit_m": 80}, {"entry_m": 160, "exit_m": 200}]}
    clean = output(d, {1: warning(10, "a"), 2: warning(10, "a"), 9: warning(10, "a")})
    assert not findings(d, clean, d, clean)["violations"]
    fault = output(d, {1: warning(10, "a"), 9: warning(10, "a"), 10: warning(10, "a"), 11: warning(10, "a")})
    report = findings(d, clean, {**d, "fault": {"name": name}}, fault)
    assert [(v["kind"], v["fix"], v["visit"]) for v in report["violations"]] == [
        ("repeat_warning_same_pass", 11, 1),
    ]
    assert report["metrics"]["repeats"] == 2
    assert report["metrics"]["clean_repeats"] == 1
    assert report["metrics"]["extra_repeats"] == 2


def test_pass_fallback_and_new_curve_without_oracle_are_visible():
    d = drive(15)
    clean = output(d, {1: warning(10, "a")}, {5: ["a"]})
    dirty = output(d, {6: warning(10, "a"), 7: warning(10, "a"), 8: warning(10, "b")})
    report = findings(d, clean, d, dirty)
    assert [v["source"] for v in report["violations"] if v["kind"] == "warning_after_pass"] == ["clean"]
    assert report["metrics"]["clean_pass_checks"] == 2
    assert report["metrics"]["no_pass_reference"] == 1


def test_warn_rate_is_sliding_window_and_counts_group_as_one_utterance():
    d = drive(300)
    for i, fix in enumerate(d["fixes"]):
        fix["t"] = i / 10
    warnings = {i: warning(10, str(i)) for i in range(95, 95 + 31)}
    _, members = warnings[95]
    warnings[95] = ("Curves ahead for the next quarter mile, keep it under 10 mph.",
                    [member("other", 10), *members])
    report = findings(d, output(d), d, output(d, warnings))
    assert {v["kind"] for v in report["violations"]} == {"max_warnings_per_km", "max_warnings_per_minute"}
    assert report["metrics"]["max_warnings_per_km"] == 31 > RATE_PER_KM
    assert report["metrics"]["max_warnings_per_minute"] == 31
    assert report["metrics"]["curve_members"] == 32
    clean = output(d, {i: warnings[i] for i in range(95, 95 + 30)})
    fault = output(d, warnings)
    relative = findings(d, clean, d, fault)
    assert not relative["violations"]
    assert relative["metrics"]["clean_max_warnings_per_km"] == 30
    assert relative["metrics"]["warning_excess_per_minute"] == 1
    assert {v["kind"] for v in findings(d, fault, d, fault)["violations"]} == {
        "max_warnings_per_km", "max_warnings_per_minute",
    }


@pytest.mark.parametrize(("station", "speed", "mph", "covered"), [
    (70, 10, 17, True), (80, 10, 17, False), (100, 10, 17, False),
    (50, 20, 17, False), (40, 20, 17, True), (70, 10, 18, False),
])
def test_visit_coverage_checks_strictly_before_entry_own_advisory_and_minimum_lead(station, speed, mph, covered):
    d = drive(30)
    d["curve_spans"] = {"a": [{"entry_m": 100, "exit_m": 120}, {"entry_m": 200, "exit_m": 220}]}
    clean = output(d, {3: warning(17, "a"), 15: warning(17, "a")})
    fault = copy.deepcopy(d)
    fault["fixes"][station // 10]["speed"] = speed
    dirty = output(fault, {station // 10: warning(mph, "a", 17), 15: warning(17, "a")})
    report = findings(d, clean, fault, dirty)
    missed = [v for v in report["violations"] if v["kind"] == "missing_curve_visit_coverage"]
    assert [(v["curve"], v["visit"]) for v in missed] == ([] if covered else [("a", 0)])
    if not covered:
        assert missed[0]["clean_lead_m"] == 70
        assert missed[0]["fault_lead_m"] == (100 - station if mph <= 17 else None)
        assert missed[0]["minimum_fault_lead_m"] == (max(30, 3 * speed) if mph <= 17 else None)


@pytest.mark.parametrize(("name", "speed", "accepted", "excused"), [
    ("dropout_5s", 10, False, "gps"),
    ("accuracy_degradation", 10, False, "gps"),
    ("low_speed_crawl", 1.5, True, "low_speed"),
    ("low_speed_crawl", 10, True, None),
    ("heading_flips", 1.5, True, None),
])
def test_visit_coverage_excuses_only_absent_or_rejected_fixes_and_low_speed_crawl(name, speed, accepted, excused):
    d = drive(15)
    d["curve_spans"] = {"a": [{"entry_m": 80, "exit_m": 100}]}
    clean = output(d, {3: warning(10, "a")})
    fault = copy.deepcopy(d)
    fault["fault"] = {"name": name}
    if name == "dropout_5s":
        del fault["fixes"][3:8]
    else:
        for f in fault["fixes"][3:8]:
            f.update(speed=speed, hacc=5 if accepted else 65)
    report = findings(d, clean, fault, output(fault))
    assert report["metrics"]["coverage_excused_gps"] == (excused == "gps")
    assert report["metrics"]["coverage_excused_low_speed"] == (excused == "low_speed")
    assert [v["kind"] for v in report["violations"]] == ([] if excused else ["missing_curve_visit_coverage"])


@pytest.mark.parametrize(("name", "kept", "excused"), [
    ("dropout_5s", (6, 7), True),
    ("dropout_5s", (5, 6, 7), False),
    ("dropout_5s", (1, 7, 8), True),
    ("background_distance_filtered", (6, 7), False),
])
def test_coverage_outage_requires_three_continuous_timely_fixes(name, kept, excused):
    d = drive(15)
    d["curve_spans"] = {"a": [{"entry_m": 110, "exit_m": 130}]}
    clean = output(d, {1: warning(10, "a")})
    fault = {**d, "fault": {"name": name},
             "fixes": [f for i, f in enumerate(d["fixes"]) if i in kept or i >= 9]}
    report = findings(d, clean, fault, output(fault))
    assert not report["violations"] if excused else report["violations"][0]["kind"] == "missing_curve_visit_coverage"
    evidence, = report["coverage_excuses"] if excused else report["violations"]
    assert evidence["accepted_fixes_before_minimum"] == len(kept)
    assert evidence["first_legal_chance_m"] == (70 if kept == (5, 6, 7) else None)


def test_recovery_reports_clean_opportunities_and_first_valid_warning():
    d = drive()
    fault = transform(d, "dropout_5s", 12)
    outage = fault["fault"]["outage_start_t"]
    ready = fault["fault"]["reacquire_t"]
    d["curve_spans"] = {
        "hidden": [{"entry_m": (outage + 3) * 10, "exit_m": (outage + 4) * 10}],
        "seen": [{"entry_m": (ready + 6) * 10, "exit_m": (ready + 10) * 10}],
        "missed": [{"entry_m": (ready + 8) * 10, "exit_m": (ready + 10) * 10}],
        "past": [{"entry_m": (ready + 2) * 10, "exit_m": (ready + 3) * 10}],
    }
    idx = next(i for i, f in enumerate(fault["fixes"]) if f["t"] == ready)
    clean = output(d, {outage: warning(10, "hidden"), ready + 1: warning(10, "seen"),
                       ready + 4: warning(10, "missed"), ready + 5: warning(10, "past")})
    fault["fixes"][idx + 1]["age"] = 8
    dirty = output(fault, {idx + 1: warning(10, "seen"), idx + 2: warning(10, "seen")})
    report = findings(d, clean, fault, dirty)
    assert report["recovery"] == {
        "callback_reacquire_t": ready, "gps_ready_t": ready, "gps_ready_delay_s": 0,
        "first_warning_t": ready + 2, "first_warning_delay_s": 2,
        "clean_warnings_during_outage": 1, "clean_warning_opportunities": 2,
        "clean_warning_opportunities_after_warmup": 1, "missing_curves": ["missed"],
    }
    assert {v["kind"] for v in report["violations"]} == {
        "action_without_gps", "missing_curve_visit_coverage",
    }
    dirty["fixes"][idx + 1]["spoken"] = None
    dirty["fixes"][idx + 1]["warned"] = []
    assert findings(d, clean, fault, dirty)["recovery"]["first_warning_delay_s"] == 2


def test_minimizer_keeps_exact_failure_and_preserves_source_time():
    d = transform(drive(30), "timestamp_jitter", 42)
    target = {50, 90, 210}

    def still_fails(candidate):
        return target <= {f["s_m"] for f in candidate["fixes"]}

    smaller = minimize_failure(d, still_fails)
    assert still_fails(smaller)
    assert smaller["fixes"] == [d["fixes"][i] for i in (5, 9, 21)]
    assert smaller["fault"] == d["fault"]
    assert smaller["minimization"]["trials"] <= 40


def test_minimizer_keeps_the_protected_observation_window():
    d = drive(30)
    result = minimize_failure(d, lambda candidate: any(f["t"] == 18 for f in candidate["fixes"]),
                              protected=range(4, 9))
    assert result["minimization"]["retained_fix_indices"] == [4, 5, 6, 7, 8, 18]


def test_misaligned_replay_output_fails_closed():
    d = drive(10)
    result = output(d)
    result["fixes"][0]["t"] = 1
    with pytest.raises(ValueError, match="not aligned"):
        findings(d, output(d), d, result)
