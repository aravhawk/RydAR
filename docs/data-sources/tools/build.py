"""Build states.json and STATES.md from rows/<ST>.json and national.json.

Usage: python3 -I docs/data-sources/tools/build.py
Each row is one jurisdiction; this script only merges and renders, it never edits facts.
"""
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
STATES = ("AL AK AZ AR CA CO CT DE DC FL GA HI ID IL IN IA KS KY LA ME MD MA MI MN MS MO MT NE NV NH NJ NM NY "
          "NC ND OH OK OR PA RI SC SD TN TX UT VT VA WA WV WI WY").split()
SCHEMA_VERSION = 1


def cell(v):
    return ("" if v is None else str(v)).replace("|", "\\|").replace("\n", " ")


def main():
    rows = {}
    for st in STATES:
        p = ROOT / "rows" / f"{st}.json"
        rows[st] = json.loads(p.read_text()) if p.exists() else {"state": st, "status": "pending"}
    national = json.loads((ROOT / "national.json").read_text())
    out = {"schema_version": SCHEMA_VERSION, "national": national, "states": [rows[s] for s in STATES]}
    (ROOT / "states.json").write_text(json.dumps(out, indent=1, ensure_ascii=False) + "\n")
    tiers = {}
    for r in rows.values():
        tiers.setdefault(r.get("tier", "pending"), []).append(r["state"])
    head = (ROOT / "tools" / "STATES_HEADER.md").read_text()
    lines = [head.rstrip(), "", "## Tier counts", ""]
    summary = (ROOT / "tools" / "STATES_SUMMARY.md").read_text().rstrip()
    for t in sorted(tiers):
        lines.append(f"- **{t}** ({len(tiers[t])}): {', '.join(tiers[t])}")
    lines += ["", summary, "", "## States", "",
              "| State | Tier | Primary source (publisher) | Endpoint (format, HTTP status, checked) | License | Coverage | Surface field | Vertex spacing (median m, v/km) | Curve inventory | Fallback | Recommendation |",
              "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |"]
    for st in STATES:
        r = rows[st]
        p = r.get("primary") or {}
        chk = p.get("endpoint_check") or {}
        lic = p.get("license") or {}
        cov = p.get("coverage") or {}
        vd = p.get("vertex_density") or {}
        surf = p.get("surface") or {}
        ci = r.get("curve_inventory") or {}
        fb = r.get("fallback") or {}
        endpoint = f"[{p.get('format', '')}]({p.get('endpoint_url', '')}) {chk.get('http_status', '')} {chk.get('checked', '')}" if p.get("endpoint_url") else ""
        licence = ("stated: " if lic.get("stated") else "not stated: ") + cell(lic.get("text"))[:220] if lic else ""
        coverage = ("all public roads" if cov.get("all_public_roads") is True else "partial" if cov.get("all_public_roads") is False else "unknown") if cov else ""
        density = f"{vd.get('median_spacing_m')} m, {vd.get('vertices_per_km')}/km" if vd else "not measured"
        curve = (f"yes: [{cell(ci.get('name'))}]({ci.get('url')})" if ci.get("available") else "none found") if ci else ""
        lines.append("| " + " | ".join([
            f"{st} {cell(r.get('name'))}", cell(r.get("tier", "pending")),
            f"[{cell(p.get('name'))}]({p.get('landing_url', '')}) ({cell(p.get('publisher'))})" if p else "pending",
            endpoint, licence, coverage, cell(surf.get("field")) if surf else "none", density, curve,
            cell(fb.get("name")), cell(r.get("recommendation"))]) + " |")
    (ROOT / "STATES.md").write_text("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
