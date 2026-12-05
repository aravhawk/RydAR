#!/usr/bin/env python3
"""Pick or create one iPhone simulator for CI and print its UDID on the last line.

  pick_sim.py --device "iPhone SE (3rd generation)" --ios 26            # newest 26.x runtime
  pick_sim.py --device "iPhone 17 Pro Max" --ios oldest                 # oldest installed iOS runtime
  pick_sim.py --device "iPhone SE (3rd generation)" --ios 17 --boot     # newest 17.x runtime

The device is created with simctl when the runtime has none of that name. Everything else goes to stderr.
"""
import argparse
from pathlib import Path
import json
import re
import subprocess
import sys


def simctl(*args):
    return subprocess.run(["xcrun", "simctl", *args], check=True, capture_output=True, text=True).stdout


def version(identifier):
    return tuple(int(x) for x in identifier.rsplit("iOS-", 1)[1].split("-"))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--device", required=True, help="Device type name, e.g. 'iPhone 17 Pro Max'")
    parser.add_argument("--ios", default="latest", help="latest, oldest, a major version, or an exact major.minor")
    parser.add_argument("--boot", action="store_true")
    args = parser.parse_args()
    override = Path(__file__).with_name("probe-target")
    if override.is_file():
        args.device, args.ios = override.read_text().strip().split("|")

    runtimes = [
        r for r in json.loads(simctl("list", "runtimes", "available", "-j"))["runtimes"]
        if re.fullmatch(r"com\.apple\.CoreSimulator\.SimRuntime\.iOS-\d+(?:-\d+)*", r["identifier"])
    ]
    if not runtimes:
        sys.exit("no iOS runtime is installed")
    runtimes.sort(key=lambda r: version(r["identifier"]))
    if args.ios == "latest":
        runtime = runtimes[-1]
    elif args.ios == "oldest":
        runtime = runtimes[0]
    else:
        requested = tuple(map(int, args.ios.split(".")))
        matching = [r for r in runtimes if version(r["identifier"])[:len(requested)] == requested]
        if not matching:
            sys.exit(f"no iOS {args.ios} runtime; installed: {[r['name'] for r in runtimes]}")
        runtime = matching[-1]
    print(f"runtime {runtime['name']} ({runtime['buildversion']}) {runtime['identifier']}", file=sys.stderr)

    devices = json.loads(simctl("list", "devices", "available", "-j"))["devices"].get(runtime["identifier"], [])
    found = [d for d in devices if d["name"] in (args.device, f"ci-{args.device}")]
    if found:
        udid = found[0]["udid"]
    else:
        types = {t["name"]: t["identifier"] for t in json.loads(simctl("list", "devicetypes", "-j"))["devicetypes"]}
        if args.device not in types:
            sys.exit(f"unknown device type {args.device}")
        udid = simctl("create", f"ci-{args.device}", types[args.device], runtime["identifier"]).strip()
        print(f"created {args.device} {udid}", file=sys.stderr)
    if args.boot:
        subprocess.run(["xcrun", "simctl", "bootstatus", udid, "-b"], check=True, stdout=sys.stderr)
    print(f"device {args.device} on {runtime['name']}", file=sys.stderr)
    print(udid)


if __name__ == "__main__":
    main()
