#!/usr/bin/env bash
set -euo pipefail

case "${1-}:$#" in
  :0|--local-only:1) ;;
  *) echo "Usage: $0 [--local-only]" >&2; exit 2 ;;
esac

cd "$(git rev-parse --show-toplevel)"
release=refs/heads/conrad/release-v2
git fetch origin refs/heads/conrad/integration:refs/remotes/origin/conrad/integration \
  refs/heads/main:refs/remotes/origin/main
main=$(git rev-parse refs/remotes/origin/main)
base=$(git rev-parse refs/remotes/origin/conrad/integration)
lease=$(git ls-remote --heads origin "$release" | cut -f1)
if [[ -n $lease ]]; then
  git fetch origin "$lease"
fi
work=$(mktemp -d)
trap 'git worktree remove --force "$work" 2>/dev/null || rmdir "$work"' EXIT
git worktree add --detach "$work" "$main"
if ! git -C "$work" merge --no-ff --no-commit "$base"; then
  conflicts=$(git -C "$work" diff --name-only --diff-filter=U)
  [[ -n $conflicts ]] || exit 1
  while IFS= read -r path; do
    case "$path" in
      README.md|web/content/pages.mjs|web/public/data-and-privacy.html|web/public/sitemap.xml|web/scripts/build-pages.mjs|web/scripts/check-seo.mjs|web/tsconfig.json|web/package-lock.json)
        git -C "$work" checkout --theirs -- "$path"
        git -C "$work" add -- "$path"
        ;;
      web/vercel.json)
        if git cat-file -e "$main:$path" 2>/dev/null; then exit 1; fi
        git -C "$work" rm -- "$path"
        ;;

      *) printf 'Unexpected release conflict: %s\n' "$path" >&2; exit 1 ;;
    esac
  done <<< "$conflicts"
fi
# Carry forward the reviewed Netlify adaptation, then apply integration's newer web changes.
web_reference=f689e4b5901b6ceb6d03baf736d6d418e1acdc9f
web_base=aef914c
if [[ -n $lease ]] && git merge-base --is-ancestor "$main" "$lease" &&
  git rev-parse --verify "$lease^2" >/dev/null 2>&1 &&
  git cat-file -e "$lease:netlify.toml" 2>/dev/null; then
  web_reference=$lease
  web_base=$(git rev-parse "$lease^2")
fi
web_paths=(README.md netlify.toml web)
git diff --exit-code "$web_reference^" "$main" -- "${web_paths[@]}"
git merge-base --is-ancestor "$web_base" "$base"
git -C "$work" restore --source="$web_reference" --staged --worktree -- "${web_paths[@]}"
web_patch="$work/.release-web.patch"
privacy_page=web/public/data-and-privacy.html
git diff --binary "$web_base" "$base" -- "${web_paths[@]}" ":(exclude)$privacy_page" > "$web_patch"
if [[ -s $web_patch ]]; then
  git -C "$work" apply --3way --index "$web_patch"
fi
rm "$web_patch"
if ! git diff --quiet "$web_base" "$base" -- "$privacy_page"; then
  (cd "$work/web" && npm ci && node scripts/build-pages.mjs)
  git -C "$work" add -- "$privacy_page"
fi
git -C "$work" diff --cached --exit-code "$base" -- ios
git -C "$work" rm -f --ignore-unmatch -- ':(glob).github/workflows/conrad-temp-*.yml' ':(glob).github/workflows/conrad-temp-*.yaml'
python3 - "$work" <<'PYDOC'
from pathlib import Path
import re
import sys

root = Path(sys.argv[1])
for doc in (root / "docs").rglob("*.md"):
    text = doc.read_text()
    updated = re.sub(
        r"\((?:\.\./)+\.github/workflows/(conrad-temp-[\w-]+\.ya?ml)(#[^)]*)?\)",
        lambda m: f"(https://github.com/aravhawk/RydAR/blob/conrad/integration/.github/workflows/{m[1]}{m[2] or ''})",
        text,
    )
    if updated != text:
        doc.write_text(updated)
PYDOC
git -C "$work" add -- docs
if git -C "$work" diff --cached --quiet; then
  echo "No temporary workflows found on $base; refusing to rebuild." >&2
  exit 1
fi
git -C "$work" commit -m 'Remove integration-only workflows for v2.0.0 (GPT 6.2 Sol medium)'
candidate=$(git -C "$work" rev-parse HEAD)
git merge-base --is-ancestor "$main" "$candidate"
git merge-base --is-ancestor "$base" "$candidate"

if [[ ${1-} != --local-only ]]; then
  git push --force-with-lease="$release:$lease" origin "$candidate:$release"
fi
printf 'Integration: %s\nRelease:     %s\n' "$base" "$candidate"
