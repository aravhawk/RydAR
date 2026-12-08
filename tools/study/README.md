# Pilot study tools

Analysis and validation for RydAR's with/without-warnings pilot study. Protocol: [docs/STUDY_PROTOCOL.md](../../docs/STUDY_PROTOCOL.md).

    pip install -r tools/study/requirements.txt

| file | what it does |
|---|---|
| analyze_study.py | Analyzes exported study CSVs (one per driver). Writes study_report.md, study_results.json and plots. |
| synth_study.py | Synthetic CSVs with a known injected effect. For validating the analysis. Not study data. |
| validate_analysis.py | Runs many synthetic studies and reports bias, coverage and false-positive rate. |
| power_analysis.py | Simulation power table with a closed-form cross-check. |
| assignment.py | Python copy of the app's trip assignment rule, tested against the same vectors as the Swift code. |
| test_study.py | pytest suite: python3 -m pytest tools/study -q |
| linux-swift/ | Runs the Swift study tests on Linux without Xcode. See its scripts. |

Try it on synthetic data:

    python3 tools/study/synth_study.py --out /tmp/synth --tau 3 --seed 1
    python3 tools/study/analyze_study.py /tmp/synth/driver_*.csv --out /tmp/synth_report --label "SYNTHETIC DATA: analysis validation only"
