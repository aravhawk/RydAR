"""What counts as a curve, in one place.

These two functions are Python copies of the rules the iPhone app applies, so every count
published by RydAR (website, README, results files) is a count of curves the app can warn on:

- can_warn            ios/RydAR/TripEngine.swift   canWarn(on:) and isRampDesign(_:)
- road_surface        ios/RydAR/Screening.swift    roadSurface(from:)

tools/stats/test_stats.py reads those Swift files and fails if the rules below drift from them.
"""

from __future__ import annotations

CARRIAGEWAY = ("single carriageway", "dual carriageway", "frontage road", "sc", "dc", "dual carriage")
PAVED_NAMES = ("asphalt", "concrete", "chipnseal", "chip seal", "chipseal")
MIN_RADIUS_FT = 50.0


def is_ramp_design(design: str | None) -> bool:
    name = (design or "").strip().lower()
    return bool(name) and name not in CARRIAGEWAY


def can_warn(quality_flags: str | None, closed_loop: int, radius_ft: float, rd_class: str | None, rd_design: str | None) -> bool:
    if (quality_flags or "").strip():
        return False
    if closed_loop:
        return False
    if radius_ft < MIN_RADIUS_FT:
        return False
    road_class = (rd_class or "").lower()
    if "private" in road_class or "ramp" in road_class:
        return False
    return not is_ramp_design(rd_design)


def road_surface(label: str | None) -> str:
    name = (label or "").strip().lower()
    if name in ("p", "paved") or name.startswith("paved ") or name.startswith("paved:") or name in PAVED_NAMES:
        return "paved"
    return "unpaved"
