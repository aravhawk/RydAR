"""Checks the iOS String Catalog. Run: python3 -m pytest tools/tests/test_i18n_catalog.py -q"""
import importlib.util
import json
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("check_catalog", REPO / "tools" / "i18n" / "check_catalog.py")
check_catalog = importlib.util.module_from_spec(spec)
spec.loader.exec_module(check_catalog)

CATALOG = REPO / "ios" / "RydAR" / "Localizable.xcstrings"
INFO = REPO / "ios" / "RydAR" / "InfoPlist.xcstrings"


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def test_every_source_literal_is_in_the_catalog_with_spanish():
    strings = load(CATALOG)["strings"]
    found = check_catalog.source_keys()
    missing = [key for key in found if key not in strings]
    assert missing == []


def test_catalog_passes_the_checker():
    assert check_catalog.main() == 0


def test_spanish_is_not_much_longer_than_english():
    strings = load(CATALOG)["strings"]
    for key, entry in strings.items():
        if entry.get("shouldTranslate") is False:
            continue
        for value in check_catalog.values_of(entry, "es"):
            assert len(value) <= len(key) * 2.0 + 8, (key, value)


def test_plural_entries_have_one_and_other_in_both_languages():
    strings = load(CATALOG)["strings"]
    plural = [key for key, entry in strings.items() if "variations" in entry["localizations"].get("es", {})]
    assert plural
    for key in plural:
        for language in ("en", "es"):
            forms = strings[key]["localizations"][language]["variations"]["plural"]
            assert set(forms) == {"one", "other"}, (key, language)


def test_info_plist_strings_have_spanish():
    strings = load(INFO)["strings"]
    for key in ("NSCameraUsageDescription", "NSLocationWhenInUseUsageDescription", "NSMotionUsageDescription", "PreciseCurve"):
        assert check_catalog.values_of(strings[key], "es"), key


def test_info_plist_english_matches_the_real_plist():
    plist = (REPO / "ios" / "RydAR" / "Info.plist").read_text(encoding="utf-8")
    strings = load(INFO)["strings"]
    for key in ("NSCameraUsageDescription", "NSLocationWhenInUseUsageDescription", "NSMotionUsageDescription", "PreciseCurve"):
        english = check_catalog.values_of(strings[key], "en")[0]
        assert english in plist, f"{key}: the English text in InfoPlist.xcstrings differs from Info.plist"
