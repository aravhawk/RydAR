#!/bin/bash
# Build the lab harness against one source tree's real engine files.
#
#   bash tools/validation-lab/build_arm.sh <arm-name> <source-tree> <work-dir> [<File.swift> <sed-expression>]
#
# With the optional mutation, that one file is copied into the scratch package (never edited in the tree)
# and the sed expression is applied to the copy; the build fails if the expression changed nothing. Used
# only for the engine-level injected-defect arm.
#
# The scratch package links exactly the files that <source-tree>/tools/replay/Sources/Replay symlinks
# from ios/RydAR (TripEngine, Screening, PassLog, SQLiteCurveStore, CompactCurveStore, RydUStore, ...),
# that tree's AppShims.swift and Linux shims, plus tools/validation-lab/harness/main.swift. Nothing under
# ios/ is copied, edited or rebuilt in place. Prints the binary path on the last line.
set -euo pipefail
ARM=$1; TREE=$(cd "$2" && pwd); WORK=$3
LAB=$(cd "$(dirname "$0")" && pwd)
PKG="$WORK/pkg-$ARM"
rm -rf "$PKG"; mkdir -p "$PKG/Sources/Lab" "$PKG/Sources/Shims"
cp -rL "$TREE/tools/replay/Sources/SQLite3" "$PKG/Sources/SQLite3"
for s in CoreLocation CoreMotion UIKit CryptoKit; do cp -rL "$TREE/tools/replay/Sources/Shims/$s" "$PKG/Sources/Shims/$s"; done
for f in "$TREE"/tools/replay/Sources/Replay/*.swift; do
  if [[ -L "$f" ]]; then ln -s "$(readlink -f "$f")" "$PKG/Sources/Lab/$(basename "$f")"; fi
done
cp "$TREE/tools/replay/Sources/Replay/AppShims.swift" "$PKG/Sources/Lab/AppShims.swift"
# Same fix as tools/brief/parity.sh: the a9086bf harness predates the StateDirectory symlink.
if [[ ! -e "$PKG/Sources/Lab/StateDirectory.swift" && -f "$TREE/ios/RydAR/StateDirectory.swift" ]]; then
  ln -s "$TREE/ios/RydAR/StateDirectory.swift" "$PKG/Sources/Lab/StateDirectory.swift"
fi
cp "$LAB/harness/main.swift" "$PKG/Sources/Lab/main.swift"
if [[ $# -ge 5 ]]; then
  target="$PKG/Sources/Lab/$4"; src=$(readlink -f "$target"); rm "$target"; sed -e "$5" "$src" > "$target"
  if cmp -s "$src" "$target"; then echo "mutation '$5' changed nothing in $4" >&2; exit 1; fi
  diff "$src" "$target" > "$WORK/arm-$ARM.mutation.diff" || true
fi
cat > "$PKG/Package.swift" <<'EOF'
// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "ValidationLabArm",
    products: [.executable(name: "lab-harness", targets: ["Lab"])],
    targets: [
        .systemLibrary(name: "SQLite3", path: "Sources/SQLite3"),
        .target(name: "CoreLocation", path: "Sources/Shims/CoreLocation"),
        .target(name: "CoreMotion", path: "Sources/Shims/CoreMotion"),
        .target(name: "UIKit", path: "Sources/Shims/UIKit"),
        .target(name: "CryptoKit", path: "Sources/Shims/CryptoKit"),
        .executableTarget(name: "Lab", dependencies: ["SQLite3", "CoreLocation", "CoreMotion", "UIKit", "CryptoKit"], path: "Sources/Lab"),
    ]
)
EOF
# Manifest of the engine sources this arm compiled: name and SHA-256 of each resolved file.
( cd "$PKG/Sources/Lab" && for f in *.swift; do printf '%s %s\n' "$(sha256sum < "$(readlink -f "$f")" | cut -c1-64)" "$f"; done ) > "$WORK/arm-$ARM.sources.txt"
(cd "$PKG" && swift build -c release --scratch-path "$WORK/build-$ARM" 2>&1 | tail -2) >&2
BIN="$WORK/build-$ARM/release/lab-harness"
[[ -x "$BIN" ]] || { echo "build failed for $ARM" >&2; exit 1; }
echo "$BIN"
