#!/usr/bin/env bash
set -euo pipefail

case "${1-}:$#" in
  :0|--local-only:1) ;;
  *) echo "Usage: $0 [--local-only]" >&2; exit 2 ;;
esac

cd "$(git rev-parse --show-toplevel)"
release=refs/heads/conrad/release-v2
git fetch origin main:refs/remotes/origin/main conrad/integration:refs/remotes/origin/conrad/integration
base=$(git rev-parse refs/remotes/origin/conrad/integration)
if [[ ${1-} != --local-only ]] && ! git merge-base --is-ancestor origin/main "$base"; then
  echo "Integration does not contain current main. Build with --local-only and reconcile before publishing." >&2
  exit 1
fi
lease=$(git ls-remote --heads origin "$release" | cut -f1)
work=$(mktemp -d)
trap 'git worktree remove --force "$work" 2>/dev/null || rmdir "$work"' EXIT
git worktree add --detach "$work" "$base"
git -C "$work" rm -f --ignore-unmatch -- ':(glob).github/workflows/conrad-temp-*.yml' ':(glob).github/workflows/conrad-temp-*.yaml'
if git -C "$work" diff --cached --quiet; then
  echo "No temporary workflows found on $base; refusing to rebuild." >&2
  exit 1
fi
git -C "$work" commit -m 'Remove integration-only workflows for v2.0.0 (GPT 6.2 Sol medium)'
candidate=$(git -C "$work" rev-parse HEAD)

if [[ ${1-} != --local-only ]]; then
  git push --force-with-lease="$release:$lease" origin "$candidate:$release"
fi
printf 'Integration: %s\nRelease:     %s\n' "$base" "$candidate"
