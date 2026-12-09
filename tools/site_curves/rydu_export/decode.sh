#!/usr/bin/env bash
set -euo pipefail
repo="$(git -C "${1:-.}" rev-parse --show-toplevel)"
cd "$(dirname "$0")"
mkdir -p swift dump
cp "$repo"/ios/RydAR/{RydUCodec,Curve,CoverageRegion,StateDirectory}.swift swift/
cat "$repo"/ios/RydAR/RydUStore.swift dump-extension.swift > swift/RydUStore.swift
cp main.swift swift/
docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/study" -w /study \
    swift:6.0 bash -eu -c 'swiftc -O -whole-module-optimization -module-cache-path /study/swift/cache swift/*.swift -o swift/rydu-dump && swift/rydu-dump input/us_exact.rydu dump'
