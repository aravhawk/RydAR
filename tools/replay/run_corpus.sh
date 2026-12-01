#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "usage: $0 WORK_DIR DRIVES_JSONL [corpus_replay.py options]" >&2
  exit 2
fi
root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
mkdir -p "$1"
work=$(cd "$1" && pwd)
drives=$2
shift 2
baseline=${DRIVE_CORPUS_BASELINE:-0664715b65f045c0916a32c47f19c100fd2654bb}
base_commit=$(git -C "$root" rev-parse --verify "$baseline^{commit}")
base_tree="$work/baseline-$base_commit"
if [[ ! -d "$base_tree" ]]; then
  git -C "$root" worktree add --detach "$base_tree" "$base_commit"
fi
if [[ $(git -C "$base_tree" rev-parse HEAD) != "$base_commit" ]] ||
  [[ -n $(git -C "$base_tree" status --porcelain -- ios) ]]; then
  echo "Baseline worktree is not the unmodified pinned engine: $base_tree" >&2
  exit 1
fi
python3 - "$root" "$base_tree" <<'PY'
from pathlib import Path
import shutil
import subprocess
import sys

root, baseline = map(Path, sys.argv[1:])
replay = Path("tools/replay/Sources/Replay")
main = replay / "main.swift"
original = subprocess.check_output(["git", "-C", str(baseline), "show", f"HEAD:{main}"], text=True)
anchor = 'case "trace":'
if 'case "corpus":' not in original:
    if original.count(anchor) != 1:
        raise SystemExit("Pinned replay entrypoint changed; cannot instrument it")
    (baseline / main).write_text(original.replace(
        anchor, 'case "corpus":\n    try runCorpus(options: cli.options, scratch: scratch)\n\n' + anchor))
    shutil.copyfile(root / replay / "Corpus.swift", baseline / replay / "Corpus.swift")
PY

build_jobs=${DRIVE_CORPUS_BUILD_JOBS:-4}
swift build --package-path "$root/tools/replay" --scratch-path "$work/candidate-build" -c release -j "$build_jobs"
swift build --package-path "$base_tree/tools/replay" --scratch-path "$work/baseline-build" -c release -j "$build_jobs"
python3 "$root/tools/replay/corpus_replay.py" \
  --replay "$work/candidate-build/release/replay" --baseline "$work/baseline-build/release/replay" \
  --work "$work/outputs" --out "$work/results.json" --drives "$drives" "$@"
