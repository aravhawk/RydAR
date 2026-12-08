#!/usr/bin/env bash
# Runs ios/RydARTests/StudyTests.swift on Linux. Needs a Swift 6 toolchain on PATH and libsqlite3-dev.
#   tools/study/linux-swift/run_tests.sh
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
"$here/link_sources.sh"
cd "$here"
swift test --filter StudyTests "$@"
