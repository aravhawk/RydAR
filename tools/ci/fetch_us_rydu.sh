#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
file=ios/RydAR/us.rydu
bytes=197717693
sha=d928ca8ed16a751e18a4a6f7cdfe90dc16f2cc056193f9dc2e87ed0dab2af617
valid() {
  [[ -f "$1" && $(wc -c < "$1" | tr -d '[:space:]') == "$bytes" ]] &&
    printf '%s  %s\n' "$sha" "$1" | shasum -a 256 --check --status
}
if valid "$file"; then
  printf 'Verified existing %s (%s bytes)\n' "$file" "$bytes"
  exit 0
fi
scratch=$(mktemp "$file.download.XXXXXX")
trap 'rm -f "$scratch"' EXIT
curl --fail --location --silent --show-error --retry 3 \
  https://github.com/aravhawk/RydAR/releases/download/data-us-exact-v1/us_exact.rydu \
  --output "$scratch"
valid "$scratch" || { echo 'US RYDU failed the pinned size or SHA-256 check' >&2; exit 1; }
mv -f "$scratch" "$file"
printf 'Downloaded and verified %s (%s bytes)\n' "$file" "$bytes"
