#!/usr/bin/env bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/../.." && pwd)"
rydu= out= states=
usage() {
    echo 'Usage: decode_rydu.sh --rydu FILE --out DIR [--states RI,DC]'
}
while (($#)); do
    case "$1" in
        --rydu|--out|--states)
            if (($# < 2)) || [[ -z "$2" || "$2" == --* ]]; then usage >&2; exit 2; fi
            case "$1" in
                --rydu) rydu="$2" ;;
                --out) out="$2" ;;
                --states) states="$2" ;;
            esac
            shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
done
if [[ ! -f "$rydu" || -z "$out" ]]; then usage >&2; exit 2; fi
rydu="$(realpath "$rydu")"
mkdir -p "$out"
out="$(realpath "$out")"
if compgen -G "$out/*.ndjson" >/dev/null; then
    echo "Use an output directory without existing NDJSON files: $out" >&2
    exit 2
fi
scratch="${RUNNER_TEMP:-$HOME/.capy/work}"
mkdir -p "$scratch"
stage="$(mktemp -d "$scratch/curves-decode.XXXXXX")"
trap 'rm -rf "$stage"' EXIT

export TMPDIR="$stage/tmp"
mkdir "$TMPDIR"
state_fips="$(python3 - "$repo" "$stage" "$states" <<'PY'
import json
import sys
from pathlib import Path

repo, stage = map(Path, sys.argv[1:3])
states = json.loads((repo / "data/county-counts.json").read_bytes())["states"]
codes = sys.argv[3].upper().split(",") if sys.argv[3] else []
if any(code not in states for code in codes):
    sys.exit("Unrecognized USPS state code in --states")
print(",".join(sorted({states[code]["counties"][0]["fips"][:2] for code in codes})))
export = repo / "tools/site_curves/rydu_export"
extension = (export / "dump-extension.swift").read_text()
main = (export / "main.swift").read_text()


def replace(text, old, new):
    if text.count(old) != 1:
        sys.exit(f"RYDU exporter changed; cannot adapt {old!r}")
    return text.replace(old, new)


extension = replace(extension, "func dump(to directory: URL) throws {",
                    "func dump(to directory: URL, states: Set<String>) throws {")
extension = replace(extension, "        for block in 0..<layout.blocks {", """
        var selected = [0]
        var expected = 0
        for group in groups {
            let included = states.isEmpty || states.contains(String(group.prefix.prefix(2)))
            selected.append(selected.last! + (included ? 1 : 0))
            if included { expected += group.count }
        }
        for block in 0..<layout.blocks {
            if selected[Int(blockMinGroup[block])] == selected[Int(blockMaxGroup[block]) + 1] { continue }""")
extension = replace(extension, "                let file: StateDump",
                    "                if !states.isEmpty && !states.contains(state) { continue }\n"
                    "                let file: StateDump")
extension = replace(extension, "precondition(count == curveCount)", "precondition(count == expected)")
main = replace(main, "CommandLine.arguments.count == 3", "CommandLine.arguments.count == 4")
main = replace(main, "isDirectory: true))", 'isDirectory: true),\n'
               '               states: Set(CommandLine.arguments[3].split(separator: ",").map(String.init)))')
(stage / "main.swift").write_text(main)
(stage / "RydUStore.swift").write_text((repo / "ios/RydAR/RydUStore.swift").read_text() + "\n" + extension)
PY
)"
cp "$repo"/ios/RydAR/{RydUCodec,Curve,CoverageRegion,StateDirectory}.swift "$stage/"
if command -v swiftc >/dev/null; then
    swiftc -O -whole-module-optimization -module-cache-path "$stage/cache" "$stage"/*.swift -o "$stage/rydu-dump"
    "$stage/rydu-dump" "$rydu" "$out" "$state_fips"
else
    docker run --rm --user "$(id -u):$(id -g)" -e TMPDIR=/build/tmp \
        -v "$stage:/build" -v "$rydu:/input.rydu:ro" -v "$out:/dump" -w /build \
        swift:6.0 bash -eu -c \
        'swiftc -O -whole-module-optimization -module-cache-path /build/cache ./*.swift -o rydu-dump && ./rydu-dump /input.rydu /dump "$1"' \
        bash "$state_fips"
fi
