"""The in-app sign log (ios/RydAR/SignLog.swift) exports the CSV that tools/advisory_validation/validate.py reads.

The Swift test SignLogTests.testTheExportMatchesTheGoldenFileInOrderOfLogging compares the exporter's output with a
literal; this test checks that the same literal is the golden file, that the header is the validator's template header
and that the file loads in validate.py with every row usable.
"""
import csv
import re
from pathlib import Path

import validate as av

REPO = Path(__file__).resolve().parents[2]
GOLDEN = REPO / "tools" / "advisory_validation" / "example_app_export.csv"
TEMPLATE = REPO / "tools" / "advisory_validation" / "template.csv"
SIGN_LOG = REPO / "ios" / "RydAR" / "SignLog.swift"
SIGN_LOG_TESTS = REPO / "ios" / "RydARTests" / "SignLogTests.swift"


def swift_header():
    return re.search(r'static let header = "([^"]+)"', SIGN_LOG.read_text()).group(1)


def swift_golden():
    text = SIGN_LOG_TESTS.read_text()
    body = re.search(r'private let goldenCSV = """\n(.*?)\n"""', text, re.S).group(1)
    return body.strip("\n") + "\n"


def test_exporter_header_is_the_validator_template_header():
    template = [ln for ln in TEMPLATE.read_text().splitlines() if ln.strip() and not ln.startswith("#")][0]
    assert swift_header() == template


def test_golden_file_is_the_text_the_swift_test_compares_against():
    assert GOLDEN.read_text() == swift_golden()


def test_golden_file_loads_in_the_validator_with_every_row_usable():
    signs, synthetic = av.load_signs(GOLDEN)
    assert synthetic is False
    assert len(signs) == 3
    assert all("error" not in s for s in signs)
    assert [s["advisory_mph"] for s in signs] == [35.0, 30.0, 40.0]
    assert [s["heading"] for s in signs] == [271.0, 130.0, None]
    assert signs[1]["notes"] == "after the bridge, gravel shoulder"
    assert signs[2]["notes"] == 'sign says "WINDING ROAD" too'
    assert [s["photo_filename"] for s in signs] == ["app-log-0001", "app-log-0002", "app-log-0003"]


def test_golden_file_is_plain_csv_with_the_header_first():
    rows = list(csv.reader(GOLDEN.read_text().splitlines()))
    assert rows[0] == swift_header().split(",")
    assert all(len(r) == len(rows[0]) for r in rows)


def test_a_note_that_looks_like_a_comment_is_quoted_and_survives():
    p = GOLDEN.parent / "_tmp_hash_note.csv"
    try:
        p.write_text(swift_header() + '\n36.0,-94.0,25,app-log-0001,90,"# starts with hash, and a comma"\n')
        signs, _ = av.load_signs(p)
        assert signs[0]["notes"] == "# starts with hash, and a comma"
        assert "error" not in signs[0]
    finally:
        p.unlink(missing_ok=True)
