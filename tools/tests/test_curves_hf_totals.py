import json
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "curves_hf"))
import export_totals  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]


def manifest(**over):
    raw = {
        "schema": "rydar-curves-tiles",
        "version": 1,
        "states": ["AL", "AR"],
        "excluded_states": ["GA"],
        "totals": {"curves": 12, "tiles": 2, "bytes": 1},
        "counties": {"01001": 5, "05007": 7},
        "source": {},
    }
    raw.update(over)
    return json.dumps(raw).encode()


def test_counts_come_from_the_manifest_and_excluded_states_keep_the_bundled_count():
    bundled = json.loads((ROOT / "web/content/stats.json").read_text())["states"]
    out = export_totals.build(manifest())
    assert out["dataset"] == json.loads(export_totals.OUT.read_text())["dataset"]
    assert out["states"]["AL"] == {"name": "Alabama", "curves": 5, "hosted": True}
    assert out["states"]["AR"]["curves"] == 7
    assert out["states"]["GA"] == {"name": "Georgia", "curves": bundled["GA"]["curves"], "hosted": False}
    assert out["total"]["hosted_curves"] == 12
    assert out["total"]["curves"] == 12 + bundled["GA"]["curves"]
    assert out["total"]["states"] == 51
    assert len(out["manifest"]["sha256"]) == 64


def test_totals_that_disagree_with_the_counties_fail():
    with pytest.raises(SystemExit):
        export_totals.build(manifest(totals={"curves": 13, "tiles": 2, "bytes": 1}))


def test_committed_file_is_internally_consistent_and_has_a_manifest_digest():
    committed = json.loads(export_totals.OUT.read_text())
    assert committed["total"]["curves"] == sum(state["curves"] for state in committed["states"].values())
    assert len(committed["manifest"]["sha256"]) == 64
