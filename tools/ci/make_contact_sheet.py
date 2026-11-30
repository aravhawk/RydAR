#!/usr/bin/env python3
"""Builds index.html from a folder of screenshots: one section per tag and variant, one cell per screen.

  make_contact_sheet.py build/ws18/screens --out build/ws18/screens/index.html
Folder layout: <tag>/<variant>/<NN-screen>.png (the UI tour writes it).
"""
import argparse
import html
from pathlib import Path


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("folder", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    shots = sorted(args.folder.glob("*/*/*.png"))
    sections = {}
    for shot in shots:
        tag, variant = shot.parent.parent.name, shot.parent.name
        sections.setdefault((tag, variant), []).append(shot)
    parts = ["<!doctype html><meta charset=utf-8><title>RydAR simulator screens</title>",
             "<style>body{font:14px system-ui;margin:24px;background:#f4f4f6;color:#111}h2{margin-top:32px}.row{display:flex;gap:10px;overflow-x:auto;padding-bottom:8px}",
             "figure{margin:0;flex:0 0 auto;width:210px}img{width:210px;border:1px solid #ccc;border-radius:8px;display:block}figcaption{font-size:12px;margin-top:4px;color:#555}</style>",
             f"<h1>RydAR simulator screens</h1><p>{len(shots)} screenshots from the XCUITest tour: light and dark, English and Spanish, default and largest accessibility text. Click an image for full size.</p>"]
    for (tag, variant), items in sections.items():
        parts.append(f"<h2>{html.escape(tag)} / {html.escape(variant)}</h2><div class=row>")
        for shot in items:
            relative = shot.relative_to(args.out.parent).as_posix()
            parts.append(f"<figure><a href='{html.escape(relative)}'><img loading=lazy src='{html.escape(relative)}'></a><figcaption>{html.escape(shot.stem)}</figcaption></figure>")
        parts.append("</div>")
    args.out.write_text("\n".join(parts))
    print(f"{len(shots)} screenshots in {len(sections)} sections -> {args.out}")


if __name__ == "__main__":
    main()
