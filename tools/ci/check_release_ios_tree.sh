#!/usr/bin/env bash
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
expected=f689e4b5901b6ceb6d03baf736d6d418e1acdc9f
release=origin/conrad/release-v2
actual=$(git rev-parse --verify "$release^{commit}")
if [[ $actual != "$expected" ]]; then
  printf 'Expected release %s, found %s. Fetch and verify PR #41.\n' "$expected" "$actual" >&2
  exit 1
fi
git diff --exit-code --stat aef914c "$release" -- ios
