import plistlib
import shutil
from pathlib import Path

import pytest

from ci.check_release_privacy import check_release_privacy


ROOT = Path(__file__).resolve().parents[2]


def test_shipped_privacy_configuration_matches_reviewed_capabilities():
    assert check_release_privacy(ROOT) == []


@pytest.mark.parametrize(("file", "key", "value"), [
    ("RydAR/Info.plist", "NSLocationAlwaysAndWhenInUseUsageDescription", "Always on"),
    ("RydAR/Info.plist", "UIBackgroundModes", ["audio", "location", "fetch"]),
    ("RydAR/Info.plist", "NSSupportsLiveActivitiesFrequentUpdates", True),
    ("RydAR/RydAR.entitlements", "com.apple.developer.carplay-driving-task", True),
    ("RydAR/RydAR.entitlements", "com.apple.developer.declared-age-range", False),
    ("RydAR/RydAR.entitlements", "com.apple.developer.declared-age-range", 1),
    ("RydAR/RydAR.entitlements", "com.apple.developer.devicecheck.appattest-environment", "development"),
    ("RydAR/PrivacyInfo.xcprivacy", "NSPrivacyTracking", True),
    ("RydAR/PrivacyInfo.xcprivacy", "NSPrivacyCollectedDataTypes", []),
    ("RydARLiveActivity/Info.plist", "NSSupportsLiveActivities", False),
])
def test_unreviewed_privacy_or_capability_change_fails(tmp_path, file, key, value):
    for relative in ("RydAR/Info.plist", "RydAR/RydAR.entitlements",
                     "RydAR/PrivacyInfo.xcprivacy", "RydARLiveActivity/Info.plist"):
        target = tmp_path / "ios" / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / "ios" / relative, target)
    changed = tmp_path / "ios" / file
    original = plistlib.loads(changed.read_bytes())
    original[key] = value
    changed.write_bytes(plistlib.dumps(original))
    assert any(file in error for error in check_release_privacy(tmp_path))
