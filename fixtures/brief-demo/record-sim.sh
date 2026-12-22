#!/bin/bash
# One-command simulator recording of the v3 two-bend demo. No taps, no manual location playback.
#
#   bash fixtures/brief-demo/record-sim.sh                # the "brief" take (about 4.5 minutes)
#   bash fixtures/brief-demo/record-sim.sh steady         # the "steady" take: 33 mph the whole way
#   bash fixtures/brief-demo/record-sim.sh brief --rehearse   # skip the offline gate, for a practice run
#
# Environment: RYDAR_DEMO_DEVICE (default "iPhone 17 Pro"), RYDAR_DEMO_HOLD (seconds each screen is held, default 3),
# RYDAR_AGENT_PORT (default 8765).
#
# What it does, in order. Any failed step stops the script with a reason:
#   1. checks Xcode and the pinned nationwide curve file (downloads it once if missing; needs network)
#   2. picks or creates and boots the simulator, and builds the app and UI tests while the Mac can still be online
#   3. asks you to take the Mac offline (the simulator uses the Mac's network) and checks that it really is
#   4. starts the host agent and the screen recording, then runs BriefDemoRecordingUITests, which taps through Curve
#      Brief, Use this brief, the trip with the location played leg by leg, Pause, end trip, and Trip Recap
#   5. stops the recording and checks every spoken cue against fixtures/brief-demo/README.md
#
# Output in build/brief-demo/<take>-<kind>-<unique>/: take-<take>.mov (video, no audio), take-<take>.srt (the spoken cues as captions, timed
# from the app's own log), events/brief-demo-<take>.jsonl, test.log, and PASS or FAIL at the end.
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT=$PWD
TAKE=brief
REHEARSE=0
for arg in "$@"; do
  case "$arg" in
    brief|steady) TAKE=$arg ;;
    --rehearse) REHEARSE=1 ;;
    *) echo "Unknown argument: $arg (expected brief, steady or --rehearse)" >&2; exit 2 ;;
  esac
done
DEVICE="${RYDAR_DEMO_DEVICE:-iPhone 17 Pro}"
PORT="${RYDAR_AGENT_PORT:-8765}"
OUTPUT_ROOT="$ROOT/build/brief-demo"
DD="$OUTPUT_ROOT/dd"
export DEVELOPER_DIR="${DEVELOPER_DIR:-$(xcode-select -p)}"
mkdir -p "$OUTPUT_ROOT"
# Xcode requires a new result bundle. Keep every take's evidence together while
# reusing the shared DerivedData cache for repeat recordings.
KIND=offline
if [[ $REHEARSE == 1 ]]; then KIND=rehearsal; fi
OUT=$(mktemp -d "$OUTPUT_ROOT/$TAKE-$KIND-XXXXXX")
printf 'This take: %s\n' "$OUT"
step() { printf '\n== %s\n' "$*"; }
AGENT=""; REC=""
stop_recording() {
  [[ -n "$REC" ]] || return 0
  kill -INT "$REC" 2>/dev/null || true
  for _ in $(seq 1 30); do kill -0 "$REC" 2>/dev/null || break; sleep 0.5; done
  if kill -0 "$REC" 2>/dev/null; then
    echo "The recorder did not stop on SIGINT; the video may be incomplete." >&2
    kill -TERM "$REC" 2>/dev/null || true
  fi
  wait "$REC" 2>/dev/null || true
  REC=""
}
cleanup() {
  stop_recording
  [[ -n "$AGENT" ]] && kill "$AGENT" 2>/dev/null || true
}
trap cleanup EXIT

step "1. Preflight"
command -v xcodebuild >/dev/null || { echo "xcodebuild not found. Install Xcode 26 and run xcode-select." >&2; exit 1; }
command -v python3 >/dev/null || { echo "python3 not found." >&2; exit 1; }
if lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
  echo "Port $PORT is in use. Stop the other host agent or set RYDAR_AGENT_PORT." >&2; exit 1
fi
bash tools/ci/fetch_us_rydu.sh

step "2. Simulator and build"
UDID=$(python3 tools/ci/pick_sim.py --device "$DEVICE" --ios latest --boot | tail -n 1)
echo "simulator $DEVICE: $UDID"
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcodebuild build-for-testing -project ios/RydAR.xcodeproj -scheme RydARUITests -destination "id=$UDID" \
  -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  > "$OUT/build.log" 2>&1 || { tail -n 40 "$OUT/build.log"; echo "Build failed; see $OUT/build.log" >&2; exit 1; }
echo "built (log: $OUT/build.log)"

step "3. Offline"
if [[ $REHEARSE == 1 ]]; then
  echo "Rehearsal: the offline gate is skipped. Do not publish this take as an airplane-mode demo."
else
  echo "Turn off the Mac's Wi-Fi and unplug any Ethernet now. The simulator has no airplane mode of its own;"
  echo "it uses the Mac's network, so an offline Mac is what makes this take honest."
  read -r -p "Press Enter when the Mac is offline. " _
  if curl -s -m 5 -o /dev/null https://www.apple.com || curl -s -m 5 -o /dev/null https://github.com; then
    echo "The Mac can still reach the internet. Take it offline and run again." >&2; exit 1
  fi
  echo "offline: confirmed (apple.com and github.com unreachable)"
fi

step "4. Record"
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 >/dev/null 2>&1 || true
SIM_UDID="$UDID" OUT_DIR="$OUT" python3 tools/ci/sim_host_agent.py --port "$PORT" > "$OUT/agent.log" 2>&1 &
AGENT=$!
for _ in $(seq 1 20); do curl -s "http://127.0.0.1:$PORT/ping" >/dev/null && break; sleep 0.5; done
AGENT_START=$(python3 - "$PORT" <<'PY'
import json, sys, time, urllib.request
ping = json.load(urllib.request.urlopen(f"http://127.0.0.1:{sys.argv[1]}/ping"))
print(time.time() - ping["uptime"])
PY
)
# Captions are timed from this moment; simctl starts writing frames within about a second of it.
VIDEO_START=$(python3 -c 'import time; print(time.time())')
# A background job in a script starts with SIGINT ignored, and recordVideo only finalizes the file on SIGINT,
# so the recorder is started with SIGINT back at its default.
python3 -c 'import os, signal, sys; signal.signal(signal.SIGINT, signal.SIG_DFL); os.execvp(sys.argv[1], sys.argv[1:])' \
  xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$OUT/take-$TAKE.mov" > "$OUT/record.log" 2>&1 &
REC=$!
OFFSET=$(python3 -c "print(round($VIDEO_START - $AGENT_START, 3))")
sleep 2

export TEST_RUNNER_RYDAR_AGENT="http://127.0.0.1:$PORT"
export TEST_RUNNER_RYDAR_TAG="brief-demo"
export TEST_RUNNER_RYDAR_DEMO="$TAKE"
export TEST_RUNNER_RYDAR_DEMO_HOLD="${RYDAR_DEMO_HOLD:-3}"
export NSUnbufferedIO=YES
set +e
xcodebuild test-without-building -project ios/RydAR.xcodeproj -scheme RydARUITests -destination "id=$UDID" \
  -derivedDataPath "$DD" -resultBundlePath "$OUT/test-$TAKE.xcresult" -parallel-testing-enabled NO \
  -only-testing:RydARUITests/BriefDemoRecordingUITests/testTwoBendDemo \
  > "$OUT/test.log" 2>&1
TEST_STATUS=$?
set -e
stop_recording
kill "$AGENT" 2>/dev/null || true; AGENT=""
xcrun simctl status_bar "$UDID" clear >/dev/null 2>&1 || true

step "5. Check"
if grep -q "testTwoBendDemo.*skipped" "$OUT/test.log"; then
  echo "The demo test was skipped; TEST_RUNNER_RYDAR_DEMO did not reach it." >&2; TEST_STATUS=1
fi
if [[ $TEST_STATUS != 0 ]]; then
  grep -E "error:|XCTAssert|failed" "$OUT/test.log" | head -n 20 || true
  echo "UI test failed (see $OUT/test.log and $OUT/test-$TAKE.xcresult)."
fi
EVENTS="$OUT/events/brief-demo-$TAKE.jsonl"
CHECK=1
if [[ -f "$EVENTS" ]]; then
  set +e
  python3 tools/brief/check_demo_events.py "$EVENTS" --take "$TAKE" --video-offset "$OFFSET" --srt "$OUT/take-$TAKE.srt"
  CHECK=$?
  set -e
else
  echo "No cue log at $EVENTS: the app never reached the agent." >&2
fi
echo
echo "video:    $OUT/take-$TAKE.mov"
echo "captions: $OUT/take-$TAKE.srt"
[[ $REHEARSE == 0 ]] && echo "Turn the Mac's Wi-Fi back on."
if [[ $TEST_STATUS == 0 && $CHECK == 0 ]]; then
  echo "PASS: keep this take."
else
  echo "FAIL: do not keep this take."
  exit 1
fi
