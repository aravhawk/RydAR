#!/usr/bin/env python3
"""Smoke test of ml/labeling in a real browser (WS19): starts label_server.py on a free port, drives the page with
Playwright (keyboard labeling, Enter to save, export), takes screenshots, and checks labels.jsonl and labels.csv.

  python3 tools/mac/label_browser_smoke.py --out docs/results/real-mac-screenshots [--browser chromium|webkit]
"""
import argparse
import csv
import json
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser()
parser.add_argument("--out", type=Path, required=True)
parser.add_argument("--browser", default="chromium", choices=["chromium", "webkit", "firefox"])
args = parser.parse_args()
args.out.mkdir(parents=True, exist_ok=True)

with socket.socket() as s:
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]

work = Path(tempfile.mkdtemp(prefix="ws19-label-"))
frames = work / "frames"
frames.mkdir()
rng = np.random.default_rng(5)
for i in range(4):
    a = np.zeros((720, 1280, 3), dtype=float)
    a[:300] = (150, 190, 235)
    a[300:] = [(95, 92, 90), (160, 140, 110), (95, 92, 90), (60, 60, 70)][i]
    a[300:] += rng.normal(0, [12, 36, 12, 10][i], a[300:].shape)
    Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.2)).save(frames / f"f{i}.jpg", quality=88)

server = subprocess.Popen([sys.executable, str(ROOT / "ml/labeling/label_server.py"), "--frames", str(frames), "--port", str(port)], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
result = {"browser": args.browser, "port": port}
try:
    for _ in range(50):
        try:
            socket.create_connection(("127.0.0.1", port), timeout=0.2).close()
            break
        except OSError:
            time.sleep(0.1)
    with sync_playwright() as p:
        browser = getattr(p, args.browser).launch()
        result["browser_version"] = browser.version
        page = browser.new_page(viewport={"width": 1280, "height": 900})
        errors = []
        page.on("pageerror", lambda e: errors.append(str(e)))
        page.on("console", lambda m: errors.append(m.text) if m.type == "error" else None)
        page.goto(f"http://127.0.0.1:{port}")
        page.wait_for_selector("img", timeout=10000)
        page.screenshot(path=str(args.out / f"label-tool-{args.browser}-1-first-frame.png"))
        for keys in (["1", "q", "a"], ["2", "w", "d"], ["1", "q", "s"]):
            for k in keys:
                page.keyboard.press(k)
            page.keyboard.press("Enter")
            time.sleep(0.4)
        page.screenshot(path=str(args.out / f"label-tool-{args.browser}-2-after-three.png"))
        page.keyboard.press("Shift+E")
        time.sleep(0.6)
        page.screenshot(path=str(args.out / f"label-tool-{args.browser}-3-exported.png"))
        result["page_errors"] = errors
        browser.close()
    lines = [json.loads(x) for x in (frames / "labels.jsonl").read_text().splitlines()]
    result["labels_jsonl"] = [{k: v for k, v in line.items() if k in ("image", "material", "friction", "uneven")} for line in lines]
    csv_path = frames / "labels.csv"
    result["labels_csv_rows"] = len(list(csv.DictReader(csv_path.open()))) if csv_path.exists() else None
    expected = [("paved", "dry", "smooth"), ("unpaved", "wet", "severe"), ("paved", "dry", "slight")]
    got = [(x["material"], x["friction"], x["uneven"]) for x in result["labels_jsonl"][:3]]
    result["expected"] = expected
    result["pass"] = got == expected and result["labels_csv_rows"] == 3 and not result["page_errors"]
finally:
    server.terminate()
    result["server_log"] = server.communicate(timeout=5)[0][-400:]
print(json.dumps(result, indent=2))
(args.out / f"label-tool-{args.browser}.json").write_text(json.dumps(result, indent=2))
sys.exit(0 if result.get("pass") else 1)
