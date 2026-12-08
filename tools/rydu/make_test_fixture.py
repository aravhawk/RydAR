#!/usr/bin/env python3
"""Writes ios/RydARTests/RydUFixtures.swift: two real RYDU files built from the OSM records of tools/osm.

  python3 tools/rydu/make_test_fixture.py --records ~/.capy/work/ws3/records --work /tmp/rydu-fixture

mini      40 curves from DC and RI (8 per block) with the export lines they were built from, so the test checks every
          decoded field against text that did not come from the encoder.
delaware  every Delaware curve (13,334) in 64 curve blocks, used by the measurement test that prints latency and memory.
"""

import argparse
import base64
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
import export_records  # noqa: E402


def build(builder: Path, export_dir: Path, out: Path, block: int, coverage: Path | None, exact_radius: bool = False) -> bytes:
    command = [str(builder), "build", "--export", str(export_dir), "--out", str(out), "--block", str(block), "--verify"]
    if exact_radius:
        command.append("--exact-radius")
    if coverage:
        command += ["--coverage", str(coverage)]
    subprocess.run(command, check=True, capture_output=True)
    return out.read_bytes()


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--records", required=True, type=Path)
    parser.add_argument("--work", required=True, type=Path)
    parser.add_argument("--builder", required=True, type=Path)
    args = parser.parse_args()
    work = args.work
    for name in ("mini", "delaware"):
        (work / name).mkdir(parents=True, exist_ok=True)
    lines = []
    for code, take in (("DC", 20), ("RI", 20)):
        export_records.export(args.records / f"{code}.sqlite", work / f"{code}.tsv")
        body = (work / f"{code}.tsv").read_text(encoding="utf-8").splitlines()[1:]
        step = len(body) // take
        lines += [(code, body[i * step]) for i in range(take)]
    for code in ("DC", "RI"):
        (work / "mini" / f"{code}.tsv").write_text("RYDU-EXPORT 1\n" + "".join(l + "\n" for c, l in lines if c == code), encoding="utf-8")
    export_records.export(args.records / "DE.sqlite", work / "delaware" / "DE.tsv")

    import json
    manifest = json.loads((ROOT / "data" / "state-manifest.json").read_text())
    manifest["packs"] = [p for p in manifest["packs"] if p["code"] in ("DC", "RI")]
    (work / "mini-coverage.json").write_text(json.dumps(manifest))
    mini = build(args.builder, work / "mini", work / "mini.rydu", 8, work / "mini-coverage.json")
    mini_exact = build(args.builder, work / "mini", work / "mini-exact.rydu", 8, work / "mini-coverage.json", exact_radius=True)
    delaware = build(args.builder, work / "delaware", work / "delaware.rydu", 64, None)

    expected = "\n".join(l for _, l in lines)
    swift = [
        "import Foundation",
        "",
        "/// Real RYDU files built from the OSM records of tools/osm by tools/rydu/make_test_fixture.py.",
        f"/// mini: {len(mini)} bytes, 40 curves of DC and RI. delaware: {len(delaware)} bytes, all {13334} Delaware curves.",
        "enum RydUFixtures {",
        "    static var mini: Data { Data(base64Encoded: miniBase64)! }",
        "    static var miniExactRadius: Data { Data(base64Encoded: miniExactRadiusBase64)! }",
        "    static var delaware: Data { Data(base64Encoded: delawareBase64)! }",
        "",
        "    /// The export lines (tools/rydu/export_records.py) the mini file was built from, in file order within each state.",
        '    static let miniExpected = """',
        expected,
        '"""',
        "",
        f'    static let miniBase64 = "{base64.b64encode(mini).decode()}"',
        "",
        f'    static let miniExactRadiusBase64 = "{base64.b64encode(mini_exact).decode()}"',
        "",
        f'    static let delawareBase64 = "{base64.b64encode(delaware).decode()}"',
        "}",
        "",
    ]
    (ROOT / "ios" / "RydARTests" / "RydUFixtures.swift").write_text("\n".join(swift), encoding="utf-8")
    print("mini", len(mini), "mini exact radius", len(mini_exact), "delaware", len(delaware))


if __name__ == "__main__":
    main()
