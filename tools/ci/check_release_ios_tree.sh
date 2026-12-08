#!/usr/bin/env bash
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
expected=878bf71da172849fc97623bb4786360783657ad9
release=origin/conrad/release-v2
actual=$(git rev-parse --verify "$release^{commit}")
if [[ $actual != "$expected" ]]; then
  printf 'Expected release %s, found %s. Fetch and verify PR #41.\n' "$expected" "$actual" >&2
  exit 1
fi
git diff --exit-code --stat d7a0daa "$release" -- ios
