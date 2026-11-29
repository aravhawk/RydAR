"""Tests for the study analysis. Run: python3 -m pytest tools/study -q

The recovery tests use synthetic data with an injected effect. They validate the analysis code.
They are not study results.
"""
import csv
import json
import os
import sys

import numpy as np
import pytest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import analyze_study as an  # noqa: E402
import assignment  # noqa: E402
import power_analysis as pa  # noqa: E402
import synth_study as syn  # noqa: E402
import check_e2e  # noqa: E402

E2E_FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "e2e")

SWIFT_ROW = (
    'p1,t1,"a,""b""",muted,randomized,18446744073709551615,adult,2026-11-28T18:00:00Z,1,'
    "41.25,30.10,45.00,120.5,4.0,3.5,22,200,paved"
)


def test_splitmix64_matches_the_swift_vectors():
    for seed, expected in assignment.SPLITMIX_VECTORS:
        assert assignment.splitmix64(seed) == expected
    assert assignment.coin(0) == "muted"
    assert assignment.coin(12345) == "on"


def test_randomized_blocks_of_two_balance_each_pair():
    prior = []
    for i in range(40):
        prior.append(assignment.assign_randomized(prior, 1000 + 7 * i))
    assert all(prior[i] != prior[i + 1] for i in range(0, 40, 2))
    assert prior.count("on") == 20


def test_loader_reads_the_app_csv_format_and_deduplicates(tmp_path):
    path = tmp_path / "a.csv"
    path.write_text(",".join(an.COLUMNS) + "\n" + SWIFT_ROW + "\n" + SWIFT_ROW + "\n")
    other = tmp_path / "b.csv"
    other.write_text(",".join(an.COLUMNS) + "\n" + SWIFT_ROW + "\n")
    data = an.load([str(path), str(other)])
    assert len(data["curve"]) == 1
    assert data["muted"][0] and data["warning_triggered"][0] and data["randomized"][0]
    assert data["entry_speed_mph"][0] == 41.25
    assert data["advisory_mph"][0] == 22


def test_loader_rejects_a_file_with_missing_columns(tmp_path):
    path = tmp_path / "bad.csv"
    path.write_text("pass_id,trip_id\n1,2\n")
    with pytest.raises(SystemExit):
        an.load([str(path)])


def test_within_curve_estimate_is_exact_without_noise():
    rng = np.random.default_rng(3)
    curve = np.repeat(np.arange(10), 8)
    t = np.tile([0, 1], 40).astype(float)
    driver = np.tile(np.repeat([0, 1], 2), 20)
    curve_effect = rng.normal(0, 5, 10)[curve]
    y = curve_effect + 100 * driver - 2.5 * t
    beta, _, _, informative = an.fe_fit(y, t, curve, driver)
    assert beta == pytest.approx(-2.5, abs=1e-9)
    assert informative == 10 + 1
    paired, curves = an.paired_curve_diff(y, t, curve)
    assert curves == 10 and paired == pytest.approx(-2.5)


def test_curves_seen_under_one_condition_carry_no_weight():
    curve = np.array([0, 0, 1, 1, 2, 2])
    t = np.array([1, 0, 1, 1, 0, 0], dtype=float)
    y = np.array([8.0, 10.0, 500.0, 600.0, -400.0, -300.0])
    assert an.fe_fit(y, t, curve)[0] == pytest.approx(-2.0)
    assert an.paired_curve_diff(y, t, curve) == (pytest.approx(-2.0), 1)


def test_t_quantiles():
    assert an.t_quantile(0.975, 1) == pytest.approx(12.7062, abs=1e-3)
    assert an.t_quantile(0.975, 10) == pytest.approx(2.2281, abs=1e-3)
    assert an.t_quantile(0.975, 10_000) == pytest.approx(1.9602, abs=1e-3)


def _analyze(seed, tau, **params):
    drivers, truth = syn.simulate(seed, tau=tau, **params)
    rows = [dict(r, driver=i) for i, rs in enumerate(drivers) for r in rs]
    d = an.build(rows)
    out = {}
    for name, (values, mask, _) in an.outcomes(d).items():
        out[name] = an.analyze_outcome(d, values, mask, 300, 100, "driver", seed)
    return out, truth


def test_recovers_an_injected_three_mph_effect_inside_every_interval():
    out, truth = _analyze(1, 3.0)
    warned = out["entry_over_advisory_warned"]
    reduction = out["warning_to_entry_reduction"]
    for key in ("within_curve_cr1_driver", "within_curve_bootstrap"):
        assert warned[key]["lo"] <= -3.0 <= warned[key]["hi"], key
        assert reduction[key]["lo"] <= 3.0 <= reduction[key]["hi"], key
        assert warned[key]["hi"] < 0
    itt = out["entry_over_advisory_all"]
    assert itt["within_curve_cr1_driver"]["lo"] <= truth["oracle_effect_entry_over_advisory_all"] <= itt["within_curve_cr1_driver"]["hi"]
    assert warned["permutation_p"] < 0.05
    assert abs(warned["within_curve_effect"] + 3.0) < 1.5


def test_zero_effect_is_not_called_significant():
    out, _ = _analyze(2, 0.0)
    warned = out["entry_over_advisory_warned"]
    assert warned["within_curve_cr1_driver"]["lo"] <= 0 <= warned["within_curve_cr1_driver"]["hi"]


def test_interval_coverage_over_many_synthetic_studies():
    hits, sims = 0, 80
    for i in range(sims):
        _, lo, hi, _, _, _, _, _ = pa.estimate(9000 + i, 3.0)
        hits += lo <= -3.0 <= hi
    assert 0.88 <= hits / sims <= 1.0


def test_command_line_writes_report_and_json_with_the_synthetic_banner(tmp_path):
    drivers, truth = syn.simulate(4, tau=3.0, drivers=6, trips=10)
    paths = syn.write(drivers, truth, str(tmp_path / "in"))
    out = tmp_path / "out"
    an.main(paths + ["--out", str(out), "--label", "SYNTHETIC DATA", "--boot", "100", "--perms", "50", "--no-plots"])
    report = (out / "study_report.md").read_text()
    assert "SYNTHETIC DATA" in report and "within-curve effect" in report
    results = json.loads((out / "study_results.json").read_text())
    assert results["summary"]["drivers"] == 6
    assert results["results"]["entry_over_advisory_warned"]["within_curve_effect"] < 0


def test_muted_only_data_reports_an_error_not_a_crash(tmp_path):
    drivers, truth = syn.simulate(5, tau=3.0, drivers=2, trips=4)
    for rows in drivers:
        for row in rows:
            row["condition"] = "muted"
    paths = syn.write(drivers, truth, str(tmp_path / "in"))
    report = an.run(paths, str(tmp_path / "out"), "", boot=20, perms=10, plots=False)
    assert "error" in report["results"]["entry_over_advisory_warned"]


def test_app_csv_to_analysis_chain_on_fixtures_exported_by_the_real_pipeline(tmp_path, capsys):
    # driver_*.csv are written by StudyEndToEndTests (real TripEngine, haden-rd.gpx, simulated driver who slows
    # 2 m/s after a warning). CI on macOS regenerates and re-checks them with the same script.
    assert check_e2e.main([E2E_FIXTURES, "--out", str(tmp_path / "report")]) == 0
    assert "OK" in capsys.readouterr().out
    results = json.loads((tmp_path / "report" / "study_results.json").read_text())
    warned = results["results"]["entry_over_advisory_warned"]
    assert warned["n_drivers"] == 4 and warned["n_on"] == warned["n_muted"] == 64
    assert abs(warned["within_curve_effect"] + 4.47) < 1.0


def test_check_e2e_rejects_a_muted_pass_without_a_counterfactual_warning_point(tmp_path):
    import shutil
    for name in os.listdir(E2E_FIXTURES):
        shutil.copy(os.path.join(E2E_FIXTURES, name), tmp_path / name)
    victim = tmp_path / "driver_00.csv"
    lines = victim.read_text().splitlines()
    cells = lines[5].split(",")
    cells[an.COLUMNS.index("warning_triggered")] = "0"
    cells[an.COLUMNS.index("warning_distance_m")] = ""
    lines[5] = ",".join(cells)
    victim.write_text("\n".join(lines) + "\n")
    assert check_e2e.main([str(tmp_path), "--out", str(tmp_path / "report")]) == 1
