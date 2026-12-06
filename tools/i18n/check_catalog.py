#!/usr/bin/env python3
"""Lists the user-facing string literals in ios/RydAR and checks them against Localizable.xcstrings.

Usage: python tools/i18n/check_catalog.py [--list]

Fails when a literal passed to a SwiftUI text API or String(localized:) has no catalog entry,
when a catalog entry has no Spanish value, or when a translation drops a format placeholder.
"""
import glob
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SOURCES = os.path.join(ROOT, "ios", "RydAR")
CATALOG = os.path.join(SOURCES, "Localizable.xcstrings")

SWIFTUI_CALLS = (
    "Text|Label|Button|Toggle|Link|Picker|Section|LabeledContent|navigationTitle|accessibilityLabel|"
    "accessibilityHint|accessibilityValue|Annotation|Menu"
)
LITERAL = r'"((?:[^"\\]|\\.)*)"'
CALL_RE = re.compile(r"\b(?:" + SWIFTUI_CALLS + r")\(\s*" + LITERAL)
LOCALIZED_RE = re.compile(r"String\(localized:\s*" + LITERAL)
LABEL_PARAM_RE = re.compile(r"\b(?:title|detail|footnote):\s*" + LITERAL)
KEY_RE = re.compile(r"LocalizedStringKey\(([^)]*)\)")
ANY_LITERAL_RE = re.compile(LITERAL)

SKIP_FILES = {"StudyScreen.swift", "StudyModel.swift", "StudyStore.swift", "DebugLog.swift"}
IDENTIFIER_HINT = re.compile(r"^[a-z][A-Za-z0-9]*$")


def to_key(literal):
    """Turn a Swift literal with interpolations into the catalog key shape, or None if it cannot be inferred."""
    if "\\(" in literal:
        return None
    return literal.replace('\\"', '"').replace("\\n", "\n")


def placeholders(text):
    return sorted(re.findall(r"%(?:\d+\$)?(?:lld|@|\.\d+f|lf|d)", text))


def source_keys():
    found = {}
    for path in sorted(glob.glob(os.path.join(SOURCES, "*.swift"))):
        name = os.path.basename(path)
        if name in SKIP_FILES:
            continue
        text = open(path, encoding="utf-8").read()
        for regex in (CALL_RE, LOCALIZED_RE, LABEL_PARAM_RE):
            for match in regex.finditer(text):
                key = to_key(match.group(1))
                if key is None or key == "" or IDENTIFIER_HINT.match(key):
                    continue
                line = text.count("\n", 0, match.start()) + 1
                found.setdefault(key, f"{name}:{line}")
        for match in KEY_RE.finditer(text):
            for literal in ANY_LITERAL_RE.finditer(match.group(1)):
                key = to_key(literal.group(1))
                if key is None or key == "":
                    continue
                line = text.count("\n", 0, match.start()) + 1
                found.setdefault(key, f"{name}:{line}")
    return found


def load_catalog():
    with open(CATALOG, encoding="utf-8") as handle:
        return json.load(handle)


def values_of(entry, language):
    localization = entry.get("localizations", {}).get(language)
    if not localization:
        return []
    if "stringUnit" in localization:
        return [localization["stringUnit"]["value"]]
    plural = localization.get("variations", {}).get("plural", {})
    return [form["stringUnit"]["value"] for form in plural.values()]


def main():
    listing = "--list" in sys.argv
    found = source_keys()
    if listing:
        for key, where in found.items():
            print(f"{where}\t{key}")
        return 0
    catalog = load_catalog()
    strings = catalog["strings"]
    problems = []
    for key, where in found.items():
        if key not in strings:
            problems.append(f"missing catalog entry: {key!r} ({where})")
    for key, entry in strings.items():
        if entry.get("shouldTranslate") is False:
            continue
        spanish = values_of(entry, "es")
        if not spanish or any(not value.strip() for value in spanish):
            problems.append(f"no Spanish value: {key!r}")
            continue
        wanted = placeholders(key)
        for value in spanish:
            if placeholders(value) != wanted:
                problems.append(f"placeholder mismatch in {key!r}: {value!r}")
    for problem in problems:
        print(problem)
    print(f"{len(strings)} catalog entries, {len(found)} source literals, {len(problems)} problems")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
