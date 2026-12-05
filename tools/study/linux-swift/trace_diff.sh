#!/usr/bin/env bash
# Proves the study hooks do not change matcher output: runs 96 simulated drives (3215 fixes) through
# TripMatcher with the working-tree TripEngine.swift and with origin/main's, and compares the traces.
#   tools/study/linux-swift/trace_diff.sh
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../../.." && pwd)
work=$(mktemp -d)
"$here/link_sources.sh"
cd "$here"
TRACE_OUT="$work/new.txt" swift test --filter TraceTests >/dev/null
git -C "$repo" show origin/main:ios/RydAR/TripEngine.swift > "$work/TripEngine.orig.swift"
backup=$(mktemp -d)
mv Sources/RydAR/StudyModel.swift Sources/RydAR/StudyStore.swift Tests/RydARTests/StudyTests.swift "$backup/"
ln -sf "$work/TripEngine.orig.swift" Sources/RydAR/TripEngine.swift
trap '"$here/link_sources.sh"; rm -rf "$backup"' EXIT
TRACE_OUT="$work/old.txt" swift test --filter TraceTests >/dev/null
wc -l "$work/old.txt" "$work/new.txt"
sha256sum "$work/old.txt" "$work/new.txt"
cmp "$work/old.txt" "$work/new.txt" && echo "IDENTICAL"
