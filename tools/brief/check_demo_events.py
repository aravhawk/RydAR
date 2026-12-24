#!/usr/bin/env python3
"""Checks a recorded two-bend demo take against the expected cues and writes captions for the video.

The debug build posts one JSON line per spoken cue to the host agent ({"type": "curve", "line": ..., "host_t": ...}).
This reads that file and checks that every advice number in the replay's expected list was heard, in order. It exits 1
if one is missing or out of order (or, with --strict, on any extra cue). The expected lists come from `replay recap --profile legs` (brief take) and
`--profile constant --speed 15` (steady take); see fixtures/brief-demo/README.md.

    check_demo_events.py EVENTS.jsonl --take brief [--video-offset SECONDS --srt take.srt]

--video-offset is the agent's uptime when the recording started, so a cue at host_t T is at T - offset in the video.
"""
import argparse
import json
import re
import sys

EXPECTED = {
    "brief": [24, 23, 20, 13, 28],
    "steady": [24, 23, 20, 13, 20, 15],
}
MPH = re.compile(r"(\d+) mph")


def stamp(seconds):
    seconds = max(0.0, seconds)
    ms = int(round(seconds * 1000))
    return f"{ms // 3600000:02d}:{ms // 60000 % 60:02d}:{ms // 1000 % 60:02d},{ms % 1000:03d}"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("events")
    parser.add_argument("--take", choices=sorted(EXPECTED), required=True)
    parser.add_argument("--video-offset", type=float)
    parser.add_argument("--srt")
    parser.add_argument("--strict", action="store_true", help="fail on extra cues too")
    args = parser.parse_args()

    cues = []
    with open(args.events) as source:
        for raw in source:
            raw = raw.strip()
            if not raw:
                continue
            event = json.loads(raw)
            if event.get("type") == "curve" and event.get("line"):
                cues.append(event)
    heard = []
    for cue in cues:
        match = MPH.search(cue["line"])
        heard.append(int(match.group(1)) if match else None)

    print(f"{len(cues)} spoken cues in {args.events}:")
    for cue, mph in zip(cues, heard):
        print(f"  t={cue.get('host_t', '?')}s  {cue['line']}")
    want = EXPECTED[args.take]
    # Every expected cue must be heard, in order. A simulator that delivers fixes more often than the replay can
    # add a cue (for example the 15 mph bend at the route end); that is listed but is not a failure. A missing or
    # reordered expected cue always fails, and with --strict any difference fails.
    position, matched, extras = 0, [], []
    for mph in heard:
        if position < len(want) and mph == want[position]:
            matched.append(mph)
            position += 1
        else:
            extras.append(mph)
    ok = position == len(want) and (not args.strict or not extras)
    print(f"advice heard {heard}, expected in order {want}: {'PASS' if ok else 'FAIL'}")
    from collections import Counter
    missing = sorted((Counter(want) - Counter(heard)).elements())
    added = sorted((Counter(heard) - Counter(want)).elements())
    if added:
        print(f"extra cues beyond the replay's list (not a failure unless --strict): {added}")
    if missing:
        print(f"missing expected cues (mph): {missing}")
    elif position < len(want):
        print("every expected cue was heard, but not in the expected order")
    if not ok:
        print("Do not keep this take. If a cue the replay speaks is missing, report it as a safety issue with the "
              "recording; do not change the expected list.", file=sys.stderr)

    if args.srt and args.video_offset is not None:
        with open(args.srt, "w") as out:
            for index, cue in enumerate(cues, 1):
                start = float(cue["host_t"]) - args.video_offset
                out.write(f"{index}\n{stamp(start)} --> {stamp(start + 4)}\n🔊 {cue['line']}\n\n")
        print(f"captions: {args.srt}")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
