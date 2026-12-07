#!/usr/bin/env bash
# Builds or re-syncs the backup branch conrad/integration-cleared-model.
#
# The branch is conrad/integration in every way except the dash-mode camera model: DashModelChoice.bundled is
# .clearedOnly and ios/RydAR/RoadSurfaceV2.mlpackage is the candidate trained only on license-cleared data
# (no RSCD in training, pretraining, or distillation). Both RSCD-trained model files are removed from the tree.
# Git history still holds it, because the branch merges conrad/integration; start from a squash if the history
# must not carry it.
#
#   tools/make_cleared_branch.sh          # build locally, leave the result for review
#   tools/make_cleared_branch.sh --push   # also push conrad/integration-cleared-model
#
# BASE_REF=origin/conrad/ws17-dash-model builds the branch from the WS17 branch before it is merged into integration.
# Run it again whenever conrad/integration changes. It is safe to repeat: it merges the new integration, then
# applies the same flip, and makes a commit only when something changed.
set -euo pipefail

BASE="${BASE_REF:-origin/conrad/integration}"
BRANCH="conrad/integration-cleared-model"
CHOICE="ios/RydAR/DashModelChoice.swift"
APP_MODEL="ios/RydAR/RoadSurfaceV2.mlpackage"
OLD_MODEL="ios/RydAR/RoadSurface.mlpackage"
CLEARED_MODEL="ios/DashModels/RoadSurfaceCleared.mlpackage"

cd "$(git rev-parse --show-toplevel)"
if [ -n "$(git status --porcelain)" ]; then
  echo "working tree is not clean; commit or stash first" >&2
  exit 1
fi

git fetch origin
if git show-ref --verify --quiet "refs/remotes/origin/$BRANCH"; then
  git checkout -B "$BRANCH" "origin/$BRANCH"
else
  git checkout -B "$BRANCH" "$BASE"
fi

if ! git merge --no-edit "$BASE"; then
  echo "Merge failed; resolve conflicts manually before continuing" >&2
  exit 1
fi

if [ ! -e "$CLEARED_MODEL" ]; then
  echo "$CLEARED_MODEL is missing after the merge; nothing to flip to" >&2
  exit 1
fi

sed -i.bak 's/static let bundled: DashModelChoice = \.[A-Za-z]*/static let bundled: DashModelChoice = .clearedOnly/' "$CHOICE"
rm -f "$CHOICE.bak"
grep -q 'bundled: DashModelChoice = .clearedOnly' "$CHOICE"

rm -rf "$APP_MODEL"
cp -R "$CLEARED_MODEL" "$APP_MODEL"
git rm -r -q -f --ignore-unmatch -- "$OLD_MODEL"
rm -rf "$OLD_MODEL"
git add -A -- "$CHOICE" "$APP_MODEL"

if [ -n "$(git diff --name-only --diff-filter=U)" ]; then
  echo "unresolved conflicts outside the files this script owns:" >&2
  git diff --name-only --diff-filter=U >&2
  exit 1
fi

if git rev-parse -q --verify MERGE_HEAD >/dev/null; then
  git commit --no-edit
fi
if ! git diff --cached --quiet; then
  git commit -m "Cleared-only dash model: DashModelChoice.bundled = .clearedOnly, RoadSurfaceV2 is the cleared-data model"
fi

if [ "${1:-}" = "--push" ]; then
  git push origin "$BRANCH"
fi
echo "branch $BRANCH is at $(git rev-parse --short HEAD)"
