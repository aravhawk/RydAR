import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "replay"))
from corpus_blue_ridge_range import MEMBERS, NEW, OLD, TARGET, audit, check_fix


def test_coverage_rewrite_preserves_all_other_replay_fields():
    before = {"spoken": OLD, "t": 478, "warned": [{"id": member} for member in sorted(MEMBERS)]}
    after = before | {"spoken": NEW}
    assert check_fix(before, after)
    for edit in ({"t": 479}, {"spoken": NEW.replace("8 mph", "7 mph")}, {"warned": []}):
        with pytest.raises(AssertionError):
            check_fix(before, after | edit)

    name = "nc-blue-ridge-forward"
    drive = {"id": name, "fixes": [{"s_m": 6814.392}], "curve_spans": {TARGET: [{"entry_m": 7033.982}]}}
    old, new = ({"id": name, "fixes": [fix]} for fix in (before, after))
    assert audit([drive], [old], [new], [new]) == (1, 1)
    with pytest.raises(AssertionError):
        audit([drive], [old], [new], [old])
