#!/bin/bash
# Plays the Curve Brief two-bend demo drive in a booted simulator. Synthetic input only.
#
#   bash fixtures/run-brief-demo.sh            # "brief" take: the brief's speeds, leg by leg (about 3 minutes)
#   bash fixtures/run-brief-demo.sh steady     # "steady" take: 15 m/s (33 mph) the whole way (about 3.5 minutes)
#   SIM=<udid> bash fixtures/run-brief-demo.sh # pick a simulator when more than one is booted
#
# simctl plays each leg at one speed, one fix per second, so the script waits out each leg before the next.
# Expected spoken lines for both takes are in fixtures/brief-demo/README.md.
set -euo pipefail
here="$(cd -- "$(dirname -- "$0")" && pwd)"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
sim="${SIM:-booted}"
take="${1:-brief}"

if [[ "$take" == "steady" ]]; then
  python3 - "$here/../ios/RydAR/DemoRoutes/shaffer-rd-two-bends.gpx" <<'PY' | xcrun simctl location "$sim" start --speed=15 --interval=1 -
import sys, xml.etree.ElementTree as ET
for p in ET.parse(sys.argv[1]).getroot().findall('{http://www.topografix.com/GPX/1/1}wpt'):
    print(p.attrib['lat'] + ',' + p.attrib['lon'])
PY
  echo "Playing the steady take at 15 m/s. Stop with: xcrun simctl location $sim clear"
  exit 0
fi

python3 - "$here/brief-demo/legs.json" <<'PY' | while IFS=$'\t' read -r speed seconds points; do
import json, sys
for leg in json.load(open(sys.argv[1]))["legs"]:
    print(f'{leg["speed_mps"]}\t{leg["seconds"]}\t' + ";".join(f"{lat},{lon}" for lat, lon in leg["points"]))
PY
  tr ';' '\n' <<<"$points" | xcrun simctl location "$sim" start --speed="$speed" --interval=1 -
  sleep "$seconds"
done
echo "Brief take finished. Stop with: xcrun simctl location $sim clear"
