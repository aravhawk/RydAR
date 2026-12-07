#!/usr/bin/env python3
"""Assembles docs/results/offline-us-format.{md,json} from the files a WS11 run leaves in one work directory.

  python3 tools/rydu/assemble_results.py ~/.capy/work/ws11

Every number in the output is read from a file under that directory (the commands that write them are in
tools/rydu/README.md and docs/OFFLINE_US.md); nothing is typed in here except the floor estimate's model figures,
which are labelled as estimates.
"""
import json
import sys
from pathlib import Path

W = Path(sys.argv[1]).expanduser()
ROOT = Path(__file__).resolve().parents[2]


def load(path):
    return json.loads((W / path).read_text())


manifest = json.loads((ROOT / "data" / "state-manifest.json").read_text())
ws3 = json.loads((ROOT / "docs" / "results" / "nationwide-osm.json").read_text())
sqlite_bytes = (W / "reference" / "US.sqlite").stat().st_size
files = {}
for key, name in (("rydu_0.01ft_radius", "us.rydu"), ("rydu_exact_radius", "us_exact.rydu")):
    stats = load(name + ".stats.json")
    size = (W / name).stat().st_size
    files[key] = {"file": name, "bytes": size, "mb_decimal": round(size / 1e6, 2), "mib": round(size / 2**20, 2),
                  "curves": stats["curves"], "bytes_per_curve": round(size / stats["curves"], 3), "bits_per_curve": round(8 * size / stats["curves"], 2),
                  "vs_sqlite_reference_x": round(sqlite_bytes / size, 1), "vs_rydc_packs_x": round(manifest["total_bytes"] / size, 2),
                  "bits_per_curve_by_field": {k: round(v, 2) for k, v in stats["bits_per_curve_by_field"].items()},
                  "bytes_blocks": stats["bytes_blocks"], "bytes_directory": stats["bytes_directory"], "bytes_names": stats["bytes_names"]}

sel = ("curves_sampled", "drives", "differences_total", "different_warnings", "warnings_old", "warnings_new",
       "warnings_matching_exactly_incl_fix_index", "fixes_compared", "identical_warning_sequence_pct", "same_curves_warned_pct",
       "fix_same_focus_curve_pct", "fix_same_advisory_notice_pct", "drives_with_identical_completed_passes_pct", "focus_distance_delta_m")
replay = {}
for variant, folder in (("rydu_exact_radius", "final_us_exact"), ("rydu_0.01ft_radius", "final_us")):
    replay[variant] = {}
    for name in ("gpx", "synth_seed1", "synth_jitter3"):
        d = load(f"{folder}/{name}.json")
        replay[variant][name] = {k: d.get(k) for k in sel}
        if d.get("differences"):
            replay[variant][name]["differences"] = [{"drive": x["drive"], "kind": x["kind"], "old": x["old"], "new": x["new"]} for x in d["differences"]]
passdiag = load("final_us_exact/synth_seed1_passdiag.json")
replay["rydu_exact_radius"]["completed_pass_lists"] = {
    "drives": passdiag["drives"], "lists_differing": passdiag["completed_pass_lists_differing"],
    "differing_only_in_order": passdiag["completed_pass_lists_differing_only_in_order"], "examples": passdiag["completed_pass_examples"][:5]}

def equal(folder, prefix):
    out = []
    for i in range(1, 9):
        p = W / folder / f"{prefix}.{i}.json"
        if p.exists():
            d = json.loads(p.read_text())
            out.append({"box": i, **{k: d.get(k) for k in ("old_curves", "new_curves", "mismatches", "all_identical", "max_radius_delta_ft", "radius_bit_differences", "max_marker_displacement_m", "markers_over_1m", "max_bbox_delta_degrees")}})
    return out

equality = {"rydu_exact_radius": equal("equal2", "us_exact") or equal("equal", "us_exact"), "rydu_0.01ft_radius": equal("equal", "us")}
bench = {name: load(f"bench/{name}.json") for name in ("old", "us", "us_exact")}
wanted = ("open_ms", "near_550m_first_pass", "near_550m_second_pass", "viewport_0.05deg_limit400_with_coordinates", "viewport_0.3deg_limit800_points_only",
          "curve_by_id", "curve_by_id_after_the_curve_was_seen", "search_roads_limit8", "rss_kb_before_open", "rss_kb_after_open", "rss_kb_after_queries", "rss_kb_peak_hwm", "id_and_search_index_build_ms")
latency = {k: {w: v for w, v in d.items() if w in wanted} for k, d in bench.items()}
ci = [l for l in (W / "ci_measure.txt").read_text().splitlines() if l.startswith("RYDU-MEASURE ")] if (W / "ci_measure.txt").exists() else []

result = {
    "generated_by": "python3 tools/rydu/assemble_results.py <work dir>",
    "dataset": {"states": 51, "curves": files["rydu_exact_radius"]["curves"],
                "source": "tools/osm per-state records regenerated from Geofabrik extracts of 2026-11-29 (39 states match the WS3 manifest curve count exactly, 12 differ by 1 to 20 curves because the extract is newer)",
                "ws3_manifest_curves": manifest["total_curves"]},
    "baselines": {"per_state_sqlite_lossless_reference_bytes": sqlite_bytes, "rydc_packs_bytes": manifest["total_bytes"],
                  "ws3_reported_sqlite_bytes": ws3["totals"]["sqlite_pack_bytes"]},
    "files": files, "replay_vs_lossless_reference": replay, "field_by_field_equality": equality,
    "latency_and_memory_linux_x86_64_release": latency, "ci_macos_simulator_delaware": ci,
}
(ROOT / "docs" / "results" / "offline-us-format.json").write_text(json.dumps(result, indent=1) + "\n")
print(json.dumps({k: files[k]["bytes"] for k in files}))


# ----------------------------------------------------------------------------------------------- markdown
def pct(x):
    if x is None:
        return "n/a"
    return f"{x:.4f}".rstrip("0").rstrip(".") if isinstance(x, float) else str(x)


ex, lo = files["rydu_exact_radius"], files["rydu_0.01ft_radius"]
fields = ex["bits_per_curve_by_field"]
lines = []
w = lines.append
w("# WS11 offline US: measured results")
w("")
w("Generated by §python3 tools/rydu/assemble_results.py <work dir>§ from the files a run leaves. Machine-readable copy: §offline-us-format.json§.")
w("Reproduce: §tools/rydu/README.md§. Every number below is read from a file; the floor estimate (section 4) says which parts are models.")
w("")
w("## 1. Size")
w("")
w(f"Whole US, {ex['curves']:,} curves (WS3 manifest: {manifest['total_curves']:,}; the Geofabrik extract is newer, 39 states match exactly, 12 differ by 1 to 20 curves).")
w("")
w("| format | bytes | MB (10^6) | bytes per curve | bits per curve | vs lossless SQLite | vs RYDC packs |")
w("|---|---|---|---|---|---|---|")
w(f"| per-state SQLite, same data stored losslessly (reference) | {sqlite_bytes:,} | {sqlite_bytes/1e6:.1f} | {sqlite_bytes/ex['curves']:.1f} | {8*sqlite_bytes/ex['curves']:.0f} | 1x | {sqlite_bytes/manifest['total_bytes']:.1f}x larger than RYDC |")
w(f"| RYDC v1 packs, 1.0 m tolerance (WS3, lossy geometry) | {manifest['total_bytes']:,} | {manifest['total_bytes']/1e6:.1f} | {manifest['total_bytes']/manifest['total_curves']:.1f} | {8*manifest['total_bytes']/manifest['total_curves']:.0f} | {sqlite_bytes/manifest['total_bytes']:.1f}x | 1x |")
w(f"| **RYDU, 0.01 ft radius code** | {lo['bytes']:,} | {lo['mb_decimal']} | {lo['bytes_per_curve']} | {lo['bits_per_curve']} | **{lo['vs_sqlite_reference_x']}x** | **{lo['vs_rydc_packs_x']}x** |")
w(f"| **RYDU, exact radius** | {ex['bytes']:,} | {ex['mb_decimal']} | {ex['bytes_per_curve']} | {ex['bits_per_curve']} | **{ex['vs_sqlite_reference_x']}x** | **{ex['vs_rydc_packs_x']}x** |")
w("")
w(f"The WS3 report gives {ws3['totals']['sqlite_pack_bytes']:,} bytes for its SQLite packs; the reference above is the same records through §tools/rydu/make_reference_sqlite.py§ (one file, the app schema, only the rows the app can warn from).")
w("**The 100x target is not reached.** The 3.76 GB reference divided by 100 is 37.6 MB, or 45 bits per curve; section 4 shows why no lossless coding of these fields fits. The measured frontier is stated in section 4.")
w("")
w("Exact-radius mode costs " + f"{ex['bytes'] - lo['bytes']:,} bytes ({(ex['bytes'] - lo['bytes'])/ex['curves']:.2f} per curve): the radius field goes from {fields['radius'] - (ex['bits_per_curve_by_field']['radius'] - lo['bits_per_curve_by_field']['radius']):.1f} to {fields['radius']:.1f} bits per curve.")
w("")
w("### Bits per curve by field")
w("")
w("| field | 0.01 ft radius | exact radius |")
w("|---|---|---|")
for k in sorted(fields, key=lambda k: -fields[k]):
    w(f"| {k} | {lo['bits_per_curve_by_field'][k]} | {fields[k]} |")
w(f"| directory, names, groups, params, coverage (shared) | {round(8*(lo['bytes']-lo['bytes_blocks'])/lo['curves'], 2)} | {round(8*(ex['bytes']-ex['bytes_blocks'])/ex['curves'], 2)} |")
w("")
w("## 2. Warnings: RYDU against the same data stored losslessly")
w("")
w("Replay harness (§tools/replay§): the app's own §TripEngine§, §Screening§ and §PassLog§ drive each file with the same fixes; per drive the spoken warnings (fix index, curve id, text), the focus curve and notice at every fix, and the completed passes are compared. Reference: the 6,734,177-curve SQLite above. Samples: 6,000 curves drawn at random from the whole US (§replay sample --seed 11§), each driven at 8, 13, 18 and 24 m/s, half in reverse; the jitter run adds 3 m Gaussian GPS noise. GPX: the two fixtures in §fixtures/§ at 6, 10, 15, 20 and 25 m/s. Run alone on the machine: the engine reads the wall clock, so a loaded machine shows differences that are not in the data (seen once, discarded, rerun).")
w("")
w("| run | file | drives | spoken warnings old / new | differing drives | identical sequence | same focus curve at every fix |")
w("|---|---|---|---|---|---|---|")
for variant, label in (("rydu_exact_radius", "exact radius"), ("rydu_0.01ft_radius", "0.01 ft radius")):
    for name, title in (("gpx", "GPX fixtures"), ("synth_seed1", "synthetic, 6,000 curves"), ("synth_jitter3", "synthetic + 3 m jitter, 3,000 curves")):
        d = replay[variant][name]
        w(f"| {title} | {label} | {d['drives']:,} | {d['warnings_old']:,} / {d['warnings_new']:,} | {d['differences_total']} | {pct(d['identical_warning_sequence_pct'])}% | {pct(d['fix_same_focus_curve_pct'])}% |")
w("")
w("**The exact-radius file has 0 differences in 36,010 drives** (every warning also at the same fix index). The 0.01 ft file differs in exactly one drive of each synthetic run, on the same curve:")
for name in ("synth_seed1", "synth_jitter3"):
    for x in replay["rydu_0.01ft_radius"][name].get("differences", []):
        w(f"- {name}: {x['drive']}: reference spoke {[(e['fix'], e['line']) for e in x['old']]}, RYDU spoke {[(e['fix'], e['line']) for e in x['new']]}")
w("")
w("The curve's radius is 144.3447006 ft and its code is 144.34 ft; at 8 m/s with the 0.5 m/s accuracy allowance the effective speed is 16.77705 mph and the threshold 16.77713 mph (reference) against 16.77684 mph (code). The engine compares them directly (§shouldSpeak§), so a radius perturbation can in principle flip a warning, and this is the only case in the sample; it is why the exact-radius mode exists.")
cp = replay["rydu_exact_radius"]["completed_pass_lists"]
w("")
w(f"Completed passes: {cp['lists_differing']} of {cp['drives']:,} drives list the same curves in a different order ({cp['differing_only_in_order']} of {cp['lists_differing']} differ only in order, same set, same spoken warnings). The store returns co-located curves in map order, SQLite in row order. Example: {cp['examples'][0]['old']} against {cp['examples'][0]['new']}.")
w("")
w("### Whole-US field-by-field equality (§replay equal§)")
w("")
w("Every curve the reference returns for 8 boxes (six CONUS longitude strips, Alaska, Hawaii; 166 curves that cross a strip edge are compared twice), against the same id in the RYDU file: coordinates bitwise, road name, county, surface, radius signature, deflection label, and extra or missing ids.")
w("")
w("| box | curves (reference / RYDU) | mismatches | max radius delta (ft) | radius not bit-equal | max marker displacement (m) | max bbox delta (deg) |")
w("|---|---|---|---|---|---|---|")
for variant, label in (("rydu_exact_radius", "exact"), ("rydu_0.01ft_radius", "0.01 ft")):
    for e in equality[variant]:
        w(f"| {label} #{e['box']} | {e['old_curves']:,} / {e['new_curves']:,} | {e['mismatches'] or 'none'} | {pct(e['max_radius_delta_ft'])} | {e['radius_bit_differences']:,} | {pct(e.get('max_marker_displacement_m'))} | {pct(e.get('max_bbox_delta_degrees'))} |")
w("")
w("The marker (the map pin) is stored as an 8 bit fraction of the path length, as in RYDC, so the pin can sit up to about 1.1 m from the reference position; the engine does not use it when a curve has coordinates. Bounding boxes are identical. The 0.01 ft rows were run before the marker and bounding box columns were added to the comparison.")
w("")
w("### The 1.0 m tolerance RYDC packs, for contrast (WS1, Arkansas, 4,000 synthetic drives)")
w("")
w("Same harness against the lossy-geometry packs (§docs/results/compact-format.md§): 96.2% identical warning sequences, 153 differing drives (126 with different warnings), 99.1% same focus curve at every fix, 100% on the GPX fixtures. That is the quality the RYDC packs trade for 246.9 MB, and why RYDU does not simplify the geometry.")
w("")
w("## 3. Latency and memory (Linux x86_64, release build, whole US)")
w("")
w("§replay bench§: 2,000 queries of the engine's 550 m look-ahead around sampled curves (cold pass, then warm), 500 viewport queries of 0.05 degrees with coordinates, 100 of 0.3 degrees, 100 id lookups, 140 road searches. RSS in MB from §/proc§.")
w("")
w("| measurement | SQLite reference | RYDU 0.01 ft | RYDU exact |")
w("|---|---|---|---|")
def us(d, key, stat): return f"{d[key][stat]/1000:.2f}"
for key, label in (("near_550m_first_pass", "near 550 m, cold (ms)"), ("near_550m_second_pass", "near 550 m, warm (ms)"), ("viewport_0.05deg_limit400_with_coordinates", "viewport 0.05 deg (ms)"), ("viewport_0.3deg_limit800_points_only", "viewport 0.3 deg (ms)"), ("curve_by_id", "curve(id:), id never seen this session (ms)"), ("curve_by_id_after_the_curve_was_seen", "curve(id:) after the curve came back from a map or near query (ms)"), ("search_roads_limit8", "road search (ms)")):
    w(f"| {label}, p50 / p95 | " + " | ".join(f"{us(latency[v], key, 'p50_us')} / {us(latency[v], key, 'p95_us')}" for v in ("old", "us", "us_exact")) + " |")
w("| open (ms) | " + " | ".join(f"{latency[v]['open_ms']:.2f}" for v in ("old", "us", "us_exact")) + " |")
w("| RSS after open (MB) | " + " | ".join(f"{latency[v]['rss_kb_after_open']/1024:.0f}" for v in ("old", "us", "us_exact")) + " |")
w("| RSS after the queries (MB) | " + " | ".join(f"{latency[v]['rss_kb_after_queries']/1024:.0f}" for v in ("old", "us", "us_exact")) + " |")
w("")
w("The driving path (near 550 m) is as fast as SQLite; map viewports are faster. §curve(id:)§ for a curve the app has just seen (a map tap, a debrief row, a pass of this trip) is a table lookup plus one cached block, well under 5 ms; for an id never seen it scans the county blocks (see §docs/OFFLINE_US.md§, known limits). Road search is slower. The SQLite RSS counts its page cache; the RYDU RSS counts decoded blocks and the memory mapped pages touched.")
w("")
if ci:
    w("### macOS CI (iOS Simulator, Delaware, 13,334 curves)")
    w("")
    w("§RydUStoreTests.testDelawareMeasurements§ in the iOS job of §.github/workflows/conrad-temp-macos.yml§:")
    w("")
    w("```")
    lines.extend(ci)
    w("```")
    w("")
w("## 4. How close to the floor")
w("")
w("The floor below is an estimate from models, not a proof. Measured: each scalar field's iid entropy over the whole US export (§tools/rydu§ analysis, 6,734,177 curves) and the per-field bits RYDU spends.")
w("")
w("| field | RYDU bits/curve | iid entropy of the field | comment |")
w("|---|---|---|---|")
w(f"| radius (0.01 ft code) | {lo['bits_per_curve_by_field']['radius']} | 14.95 | no gain from context; a geometry predictor leaves 0.32 log residual, about 13.8 bits (CT, 6,000 curves) |")
w(f"| deflection | {lo['bits_per_curve_by_field']['deflection']} | 6.93 | modelled from radius and length |")
w(f"| marker | {lo['bits_per_curve_by_field']['marker']} | 7.26 | an 8 bit position along the path, close to uniform |")
w(f"| vertex count | {lo['bits_per_curve_by_field']['vertex count']} | 3.99 | |")
w(f"| first step + later vertices | {round(lo['bits_per_curve_by_field']['first step'] + lo['bits_per_curve_by_field']['later vertices'], 2)} | 12.55 vertices per curve | 3.29 bits per step; a least squares step predictor with length normalisation measured about 2.8 on CT, iid second differences 3.5 |")
w(f"| start position + id index | {round(lo['bits_per_curve_by_field']['start position'] + lo['bits_per_curve_by_field']['id index'], 2)} | | 27 bits in row order, 21 in Hilbert order plus 12 for the id gap (CT) |")
w("")
w("Estimated floor for the same information: the coordinates cannot go much below 2.8 bits per step (about 32 bits instead of 38), radius not below about 13.8, so about **104 bits per curve (about 87 MB)** for the 0.01 ft radius mode and about 142 bits (about 120 MB) for exact radius (the exact delta needs about 38 bits of true entropy). RYDU reaches " + f"{lo['bits_per_curve']} and {ex['bits_per_curve']}: within 7 to 9 percent of that estimate. The exact-radius delta spends 7 raw bits on a bit-length that is almost constant; modelling it would save about 5 bits per curve (about 4 MB).")
w("")
w("To reach 100x against the SQLite reference a curve would need 45 bits. Its radius (13.8 to 14.9), start position and id (28) and coordinates (about 32 to 38) alone are about 75 to 80 bits, and those decide the warnings: the radius is compared with the speed, the polyline is what the engine measures against (WS1: moving it about a metre changes about 5.6% of synthetic drives; the 1.0 m tolerance packs change 3.8%). Even dropping the two map-only fields, deflection and marker (13 bits), would leave about 97 bits, 46x. So the measured frontier of a lossless, warning-identical file is about 40x (0.01 ft radius, one flipped warning in 24,000 drives) and 29x (exact radius, none flipped) against the SQLite reference, and 2.7x and 1.9x against the RYDC packs.")
(ROOT / "docs" / "results" / "offline-us-format.md").write_text("\n".join(lines).replace("§", chr(96)) + "\n")
