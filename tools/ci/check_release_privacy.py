#!/usr/bin/env python3
import plistlib
from pathlib import Path


def check_release_privacy(root: Path) -> list[str]:
    def load(file: str) -> dict:
        return plistlib.loads((root / "ios" / file).read_bytes())

    errors = []
    app = load("RydAR/Info.plist")
    if (sorted(app.get("UIBackgroundModes", [])) != ["audio", "location"]
            or any(key.startswith("NSLocationAlways") for key in app)
            or not all(app.get(key) for key in (
                "NSLocationWhenInUseUsageDescription", "NSMotionUsageDescription", "NSCameraUsageDescription"
            ))
            or not app.get("NSLocationTemporaryUsageDescriptionDictionary", {}).get("PreciseCurve")):
        errors.append("RydAR/Info.plist: expected only audio/location background modes and the reviewed purpose keys")
    if app.get("NSSupportsLiveActivities") is not True or app.get("NSSupportsLiveActivitiesFrequentUpdates"):
        errors.append("RydAR/Info.plist: standard Live Activity support only")

    extension = load("RydARLiveActivity/Info.plist")
    if (extension.get("NSSupportsLiveActivities") is not True
            or extension.get("NSSupportsLiveActivitiesFrequentUpdates")
            or extension.get("NSExtension", {}).get("NSExtensionPointIdentifier") != "com.apple.widgetkit-extension"):
        errors.append("RydARLiveActivity/Info.plist: expected the standard WidgetKit Live Activity extension")

    entitlements = load("RydAR/RydAR.entitlements")
    if (entitlements.pop("com.apple.developer.declared-age-range", None) is not True
            or entitlements != {"com.apple.developer.devicecheck.appattest-environment": "production"}):
        errors.append("RydAR/RydAR.entitlements: expected Declared Age Range and production App Attest only")

    manifest = load("RydAR/PrivacyInfo.xcprivacy")
    functionality = "NSPrivacyCollectedDataPurposeAppFunctionality"
    analytics = "NSPrivacyCollectedDataPurposeAnalytics"
    expected = {
        "NSPrivacyCollectedDataTypePreciseLocation": (True, {functionality, analytics}),
        "NSPrivacyCollectedDataTypeDeviceID": (False, {functionality}),
        "NSPrivacyCollectedDataTypeOtherUsageData": (False, {functionality, analytics}),
        "NSPrivacyCollectedDataTypeEmailAddress": (True, {functionality}),
        "NSPrivacyCollectedDataTypeCustomerSupport": (True, {functionality}),
    }
    collected = manifest.get("NSPrivacyCollectedDataTypes", [])
    if (manifest.get("NSPrivacyTracking") is not False
            or manifest.get("NSPrivacyTrackingDomains") != []
            or len(collected) != len(expected)
            or {entry.get("NSPrivacyCollectedDataType"): (entry.get("NSPrivacyCollectedDataTypeLinked"), set(entry.get("NSPrivacyCollectedDataTypePurposes", [])))
                for entry in collected} != expected
            or any(type(entry.get("NSPrivacyCollectedDataTypeLinked")) is not bool
                   or entry.get("NSPrivacyCollectedDataTypeTracking") is not False for entry in collected)
            or manifest.get("NSPrivacyAccessedAPITypes") != [{
                "NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryUserDefaults",
                "NSPrivacyAccessedAPITypeReasons": ["CA92.1"],
            }]):
        errors.append("RydAR/PrivacyInfo.xcprivacy: expected the reviewed linked/unlinked, non-tracking data types and UserDefaults reason")
    return errors


if __name__ == "__main__":
    findings = check_release_privacy(Path(__file__).resolve().parents[2])
    if findings:
        raise SystemExit("\n".join(findings))
    print("Release privacy manifest, entitlements and capabilities consistent.")
