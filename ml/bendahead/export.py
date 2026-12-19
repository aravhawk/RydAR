"""Export a frozen BendNet run for the phone (research build only) plus a parity fixture.

    python -m bendahead.export --run ml/runs/bendahead --out ml/runs/bendahead/ondevice

Writes `bendahead_ondevice.json` (geometry constants and the order model's seed
ensemble) and `parity_fixture.json` (road polylines with the Python scores),
which `swift/` checks against its own forward pass.

The weights are trained on Argoverse 2 (CC BY-NC-SA 4.0). They are not cleared
for public release. This script refuses to write into `ios/` and refuses
`--public` while `bendahead.LICENSE_STATUS` is not "cleared".
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import random
from pathlib import Path

from . import LICENSE_STATUS
from . import geometry as g
from .evaluate import load_frozen

REPO = Path(__file__).resolve().parents[2]


def bend_scores(points, nets):
    """What the phone computes: every bend on a travel-order polyline and its rank score."""
    rp, _ = g.resample(points, g.STEP_M)
    kappa = g.signed_curvature(rp)
    out = []
    for b in g.detect_bends(kappa):
        x = g.profile(kappa, b.start, b.sign)
        preds = [n.predict(x) for n in nets]
        fixed = -math.log(b.min_radius_m) + 2.0 * math.log(max(1.0, b.length_m))  # baselines radius_plus_length_w2.0
        out.append({"entry_index": b.start, "apex_index": b.apex, "sign": b.sign, "fixed_score": fixed, "length_m": b.length_m,
                    "min_radius_m": b.min_radius_m, "deflection_deg": b.deflection_deg,
                    "profile": x, "score": sum(p[0] for p in preds) / len(preds),
                    "onset_m": sum(p[1] for p in preds) / len(preds)})
    return out


def fixture_roads(seed=7, n=40):
    """Travel-order polylines (meters) with bends of several shapes and GPS-like vertex noise."""
    from .synthetic import _road, _transform

    shapes = ("opens_up", "tightens_late", "constant", "gentle")

    rng = random.Random(seed)
    roads = []
    for i in range(n):
        pts, _, _ = _road(shapes[i % len(shapes)], rng, rng.choice((-1, 1)))
        pts = pts[::8]  # sparse vertices, like a map polyline
        pts = [(x + rng.gauss(0, 0.15), y + rng.gauss(0, 0.15)) for x, y in pts]
        roads.append(_transform(pts, rng.uniform(-500, 500), rng.uniform(-500, 500), rng.uniform(-math.pi, math.pi)))
    return roads


def export(run, out, public=False):
    out = Path(out).resolve()
    if (REPO / "ios") in out.parents or out == REPO / "ios":
        raise SystemExit("refusing to write BendAhead weights into ios/: they stay in the research build")
    if public and LICENSE_STATUS != "cleared":
        raise SystemExit(f"license status is {LICENSE_STATUS!r}: Argoverse 2 weights are not cleared for public release")
    frozen, nets, frozen_sha = load_frozen(run)
    order = nets["order"]
    payload = {
        "format": "bendahead-ondevice-v1",
        "license_status": LICENSE_STATUS,
        "distribution": "research-build-only" if LICENSE_STATUS != "cleared" else "cleared",
        "training_data": "Argoverse 2 Motion Forecasting (CC BY-NC-SA 4.0): Austin, Detroit, Miami, Palo Alto",
        "use": "rank bends for review or prioritization only; never sets an advisory speed; never suppresses, delays, or silences a warning",
        "frozen_sha256": frozen_sha,
        "geometry": {
            "step_m": g.STEP_M, "curvature_half_window_m": g.CURVATURE_HALF_WINDOW_M,
            "bend_on_curvature": g.BEND_ON_CURVATURE, "bend_min_deflection_deg": g.BEND_MIN_DEFLECTION_DEG,
            "bend_max_min_radius_m": g.BEND_MAX_MIN_RADIUS_M, "bend_merge_gap_m": g.BEND_MERGE_GAP_M,
            "profile_stations_m": list(g.PROFILE_STATIONS_M), "profile_smooth_m": g.PROFILE_SMOOTH_M,
            "curvature_scale": g.CURVATURE_SCALE,
        },
        "models": [n.to_dict() for n in order],
    }
    payload["params"] = sum(n.n_params for n in order)
    out.mkdir(parents=True, exist_ok=True)
    body = json.dumps(payload, separators=(",", ":"))
    (out / "bendahead_ondevice.json").write_text(body)
    roads = fixture_roads()
    fixture = {"roads": [{"points": r, "bends": bend_scores(r, order)} for r in roads]}
    (out / "parity_fixture.json").write_text(json.dumps(fixture))
    info = {"weights_bytes_json": len(body), "params": payload["params"], "float64_bytes": 8 * payload["params"],
            "sha256": hashlib.sha256(body.encode()).hexdigest(), "license_status": LICENSE_STATUS,
            "fixture_bends": sum(len(r["bends"]) for r in fixture["roads"])}
    (out / "export_info.json").write_text(json.dumps(info, indent=2) + "\n")
    print(json.dumps(info, indent=2))
    return info


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--run", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--public", action="store_true", help="refused until the license is cleared")
    a = ap.parse_args(argv)
    export(a.run, a.out, a.public)


if __name__ == "__main__":
    main()
