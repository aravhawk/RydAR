#!/usr/bin/env python3
"""Sample CPU, memory and macOS 'power' (energy impact) of the simulator-hosted app process with top (WS19).

  python3 tools/mac/profile_process.py --udid UDID --out samples.csv --seconds 640 [--interval 2]

Waits for the app process (CoreSimulator/Devices/<udid>/.../RydAR.app/RydAR) to appear, then records one row per sample:
elapsed seconds, cpu percent of one core (top), resident memory (top, MB), power (top's energy impact), threads.
The app runs as a normal Mac process under the simulator, so these are Mac numbers for a Mac-compiled arm64 binary
on Apple silicon. They are NOT iPhone numbers.
"""
import argparse
import csv
import subprocess
import time

p = argparse.ArgumentParser()
p.add_argument("--udid", required=True)
p.add_argument("--out", required=True)
p.add_argument("--seconds", type=int, default=640)
p.add_argument("--interval", type=int, default=2)
p.add_argument("--wait", type=int, default=900)
a = p.parse_args()

pid = None
deadline = time.time() + a.wait
while time.time() < deadline and not pid:
    out = subprocess.run(["pgrep", "-f", f"CoreSimulator/Devices/{a.udid}/.*/RydAR.app/RydAR"], capture_output=True, text=True).stdout.split()
    pid = out[0] if out else None
    time.sleep(0.5)
if not pid:
    raise SystemExit("app process never appeared")

def mem_mb(text):
    text = text.strip().rstrip("+-")
    for suffix, factor in (("G", 1024.0), ("M", 1.0), ("K", 1 / 1024.0), ("B", 1 / 1048576.0)):
        if text.endswith(suffix):
            return float(text[:-1]) * factor
    return float(text)

count = a.seconds // a.interval
proc = subprocess.Popen(["top", "-pid", pid, "-l", str(count + 1), "-s", str(a.interval), "-stats", "pid,cpu,mem,power,threads"], stdout=subprocess.PIPE, text=True)
start = time.time()
sample = 0
count_rows = 0
with open(a.out, "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["elapsed_s", "cpu_percent_of_one_core", "mem_mb", "power_energy_impact", "threads"])
    f.flush()
    for line in proc.stdout:
        parts = line.split()
        if len(parts) == 5 and parts[0] == pid:
            sample += 1
            if sample == 1:
                continue
            w.writerow([round(time.time() - start, 1), float(parts[1]), round(mem_mb(parts[2]), 1), float(parts[3]), int(parts[4].rstrip("+-").split("/")[0])])
            f.flush()
            count_rows += 1
print(pid, count_rows, "samples", flush=True)
