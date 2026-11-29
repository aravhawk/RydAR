#!/usr/bin/env bash
# Symlinks the real app sources into the scratch package.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../../.." && pwd)
for f in Screening SurfaceFusion Curve OnsetNet Tread PassLog SQLiteCurveStore DebugLog TripEngine StudyModel StudyStore; do
  ln -sf "$repo/ios/RydAR/$f.swift" "$here/Sources/RydAR/$f.swift"
done
ln -sf "$repo/ios/RydARTests/StudyTests.swift" "$here/Tests/RydARTests/StudyTests.swift"
ln -sf "$repo/ios/RydARTests/StudyEndToEndTests.swift" "$here/Tests/RydARTests/StudyEndToEndTests.swift"
