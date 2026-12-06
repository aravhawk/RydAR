import json
import os
from pathlib import Path
import subprocess
import sys

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "replay"))
from corpus_faults import transform
from corpus_replay import read_rows, stable_seed, write_rows
from corpus_speed_caps import compare_rows


@pytest.mark.parametrize(
    ("changes", "allowed"),
    [
        ({"spoken": "Curves ahead for the next 600 feet, keep it under 17 mph."}, True),
        ({"spoken": "Curves ahead for the next 600 feet, keep it under 21 mph."}, False),
        ({"spoken": "Curves ahead for the next 500 feet, keep it under 17 mph."}, False),
        ({"spoken": None}, False),
        ({"t": 1000, "spoken": "Curves ahead for the next 600 feet, keep it under 17 mph."}, False),
        ({"warned": ["other"], "spoken": "Curves ahead for the next 600 feet, keep it under 17 mph."}, False),
    ],
)
def test_speed_cap_audit_rejects_changes_other_than_lowered_speed(changes, allowed):
    before = {"t": 999, "warned": ["curve"], "spoken": "Curves ahead for the next 600 feet, keep it under 20 mph."}
    assert compare_rows(before, before | changes) is allowed


def test_montana_overlapping_groups_only_lower_second_cue(tmp_path):
    names = ("RYDAR_REPLAY_BASELINE", "RYDAR_REPLAY_CANDIDATE", "RYDAR_REPLAY_ROUTES", "RYDAR_REPLAY_SQLITE")
    if not all(os.environ.get(name) for name in names):
        pytest.skip("requires the frozen and candidate replay binaries and national corpus artifacts")
    baseline, candidate, routes, sqlite = (Path(os.environ[name]).resolve() for name in names)
    drive_id = "mt-beartooth-forward"
    fault = "gps_jitter_3m"
    drive = next(row for row in read_rows(routes) if row["id"] == drive_id)
    inp = tmp_path / "input.jsonl"
    write_rows(inp, [transform(drive, fault, stable_seed(23, drive_id, fault))])
    outline = tmp_path / "world.json"
    outline.write_text(json.dumps({"rings": [[-179.9, -89, 179.9, -89, 179.9, 89, -179.9, 89, -179.9, -89]]}))

    def replay(binary, label):
        out = tmp_path / f"{label}.jsonl"
        subprocess.run(
            [binary, "corpus", "--input", inp, "--out", out, "--arm", "launch", "--scratch",
             tmp_path / label, "--arkansas-legacy", sqlite, "--arkansas-outline", outline],
            check=True, timeout=180, env={**os.environ, "SWIFT_DETERMINISTIC_HASHING": "1"},
        )
        return next(read_rows(out))["fixes"]

    old, new = replay(baseline, "baseline"), replay(candidate, "candidate")
    assert "under 17 mph" in old[998]["spoken"]
    assert "under 20 mph" in old[999]["spoken"]
    assert new[999]["spoken"] == old[999]["spoken"].replace("under 20 mph", "under 17 mph")
    for before, after in zip(old, new, strict=True):
        if before == after:
            continue
        assert compare_rows(before, after)
