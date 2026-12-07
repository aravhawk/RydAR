#!/bin/bash
# Runs the RydARUITests scheme with the host agent and the local https pack server alive.
#   run_ui_tests.sh <simulator udid> <name> [extra xcodebuild arguments, e.g. -only-testing:...]
# Environment: TAG (screenshot folder), STUDY=1 for a -DSTUDY_ENABLED build. Writes build/<name>.log and build/<name>.xcresult.
set -uo pipefail
bash tools/ci/fetch_us_rydu.sh || exit $?
UDID="${1:?simulator udid}"
NAME="${2:?result name}"
shift 2
OUT="${OUT_DIR:-build/ws18}"
AGENT_PORT="${RYDAR_AGENT_PORT:-8765}"
PACKS_PORT="${RYDAR_PACKS_PORT:-8766}"
DERIVED_DATA="${RYDAR_DERIVED_DATA:-build/dd}"
mkdir -p "$OUT" build
rm -rf "build/$NAME.xcresult"

SIM_UDID="$UDID" OUT_DIR="$OUT" python3 tools/ci/sim_host_agent.py --port "$AGENT_PORT" > "build/agent-$NAME.log" 2>&1 &
AGENT=$!
PACKS=""
if [ -f "$OUT/tls/cert.pem" ] && [ -f "$OUT/statepack/manifest.json" ]; then
  python3 tools/ci/serve_statepacks.py --dir "$OUT/statepack" --port "$PACKS_PORT" --cert "$OUT/tls/cert.pem" --key "$OUT/tls/key.pem" > "build/packs-$NAME.log" 2>&1 &
  PACKS=$!
fi
sleep 3
curl -s "http://127.0.0.1:$AGENT_PORT/ping" && echo
[ -n "$PACKS" ] && curl -s --cacert "$OUT/tls/cert.pem" "https://127.0.0.1:$PACKS_PORT/manifest.json" | head -c 200 && echo

export TEST_RUNNER_RYDAR_AGENT="http://127.0.0.1:$AGENT_PORT"
export TEST_RUNNER_RYDAR_PACKS="https://127.0.0.1:$PACKS_PORT"
export TEST_RUNNER_RYDAR_TAG="${TAG:-local}"
export TEST_RUNNER_RYDAR_STUDY="${STUDY:-}"
export TEST_RUNNER_RYDAR_SOAK_SECONDS="${RYDAR_SOAK_SECONDS:-}"
if [ -n "${RYDAR_WS24_MODE:-}" ]; then export TEST_RUNNER_RYDAR_WS24_MODE="$RYDAR_WS24_MODE"; fi
export TEST_RUNNER_RYDAR_SOAK_CORPUS="${RYDAR_SOAK_CORPUS:-}"
export NSUnbufferedIO=YES

xcodebuild test \
  -project ios/RydAR.xcodeproj -scheme RydARUITests \
  -destination "id=$UDID" -derivedDataPath "$DERIVED_DATA" \
  -resultBundlePath "build/$NAME.xcresult" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  "$@" 2>&1 | tee "build/$NAME.log" | tail -n 120
STATUS=${PIPESTATUS[0]}

kill "$AGENT" ${PACKS:+"$PACKS"} 2>/dev/null || true
exit "$STATUS"
