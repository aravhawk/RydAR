import copy
import json
import math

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


def warning(speed, curve):
    return f"Slow to {speed} mph for the curve ahead.", [{"id": curve, "distance_m": 45}]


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


def test_speed_post_pass_duplicates_and_group_range_have_separate_evidence():
    d = drive(25)
    d["curve_spans"] = {
        "a": [{"entry_m": 70, "exit_m": 80}],
        "b": [{"entry_m": 170, "exit_m": 190}],
    }
    clean = output(d, {2: warning(10, "a"), 10: warning(20, "b")}, {11: ["a"], 22: ["b"]})
    group = ("Curves ahead for the next 400 feet, keep it under 15 mph.",
             [{"id": "a", "distance_m": 45, "reach_m": 60},
              {"id": "b", "distance_m": 120, "reach_m": 126}])
    dirty = output(d, {3: group, 4: warning(10, "a"), 9: warning(10, "a")})
    report = findings(d, clean, d, dirty)
    assert {(v["kind"], v["fix"], v["curve"]) for v in report["violations"]} == {
        ("higher_speed", 3, "a"),
        ("group_range_short", 3, "b"),
        ("group_route_range_short", 3, "b"),
        ("repeat_warning_same_pass", 4, "a"),
        ("warning_after_pass", 9, "a"),
    }
    assert report["metrics"]["physical_pass_checks"] == 4
    assert report["metrics"]["group_members_route_checked"] == 2


def test_pass_fallback_and_new_curve_without_oracle_are_visible():
    d = drive(15)
    clean = output(d, {1: warning(10, "a")}, {5: ["a"]})
    dirty = output(d, {6: warning(10, "a"), 8: warning(10, "b")})
    report = findings(d, clean, d, dirty)
    assert [(v["kind"], v["source"]) for v in report["violations"]] == [("warning_after_pass", "clean")]
    assert report["metrics"]["clean_pass_checks"] == 1
    assert report["metrics"]["no_pass_reference"] == 1


def test_warn_rate_is_sliding_window_and_counts_group_as_one_utterance():
    d = drive(300)
    for i, fix in enumerate(d["fixes"]):
        fix["t"] = i / 10
    warnings = {i: warning(10, str(i)) for i in range(95, 95 + 31)}
    _, members = warnings[95]
    warnings[95] = ("Curves ahead for the next quarter mile, keep it under 10 mph.",
                    [{"id": "other", "reach_m": 50}, *members])
    report = findings(d, output(d), d, output(d, warnings))
    assert {v["kind"] for v in report["violations"]} == {"max_warnings_per_km", "max_warnings_per_minute"}
    assert report["metrics"]["max_warnings_per_km"] == 31 > RATE_PER_KM
    assert report["metrics"]["max_warnings_per_minute"] == 31
    assert report["metrics"]["curve_members"] == 32


def test_recovery_reports_clean_opportunities_and_first_valid_warning():
    d = drive()
    fault = transform(d, "dropout_5s", 12)
    outage = fault["fault"]["outage_start_t"]
    ready = fault["fault"]["reacquire_t"]
    idx = next(i for i, f in enumerate(fault["fixes"]) if f["t"] == ready)
    clean = output(d, {outage: warning(10, "hidden"), ready + 1: warning(10, "seen"),
                       ready + 4: warning(10, "missed")}, {ready + 5: ["seen"]})
    fault["fixes"][idx + 1]["age"] = 8
    dirty = output(fault, {idx + 1: warning(10, "seen"), idx + 2: warning(10, "seen")})
    report = findings(d, clean, fault, dirty)
    assert report["recovery"] == {
        "callback_reacquire_t": ready, "gps_ready_t": ready, "gps_ready_delay_s": 0,
        "first_warning_t": None, "first_warning_delay_s": None,
        "clean_warnings_during_outage": 1, "clean_warning_opportunities": 2,
        "clean_warning_opportunities_after_warmup": 1, "missing_curves": ["missed"],
    }
    assert {v["kind"] for v in report["violations"]} == {
        "action_without_gps", "repeat_warning_same_pass", "missing_warning_after_dropout",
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
