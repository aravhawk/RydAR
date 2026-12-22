import json
from pathlib import Path


SOURCES = Path(__file__).with_name("sources.json")
FORMAT_URL = "https://github.com/aravhawk/rydar/blob/main/tools/curves_hf/README.md"


def size_category(count):
    buckets = ("1K", "10K", "100K", "1M", "10M", "100M", "1B", "10B", "100B", "1T")
    lower = None
    for power, upper in enumerate(buckets, 3):
        if count < 10**power:
            return f"{lower}<n<{upper}" if lower else "n<1K"
        lower = upper
    return "n>1T"


def render_card(manifest):
    sources = json.loads(SOURCES.read_text(encoding="utf-8"))
    totals = manifest["totals"]
    included = manifest["states"]
    excluded = manifest["excluded_states"]
    no_grant = {source["state"] for source in sources if not source["redistribution_grant"]}
    exclusions = ", ".join(
        f"{state} (no explicit redistribution grant)" if state in no_grant
        else f"{state} (omitted by the release configuration)"
        for state in excluded
    )
    lines = [
        "---",
        "license: other",
        "license_name: Mixed source terms (see Data sources and licenses)",
        "pretty_name: RydAR Road Curves",
        "tags:",
        "- geospatial",
        "- roads",
        "- curves",
        "size_categories:",
        f'- "{size_category(totals["curves"])}"',
        "---",
        "",
        "# RydAR Road Curves",
        "",
        "Every road curve RydAR can warn about in the included states, stored as compact, "
        "delta-encoded JSON in gzip-compressed tiles.",
        "",
        f'- **Curves:** {totals["curves"]:,}',
        f'- **Tiles:** {totals["tiles"]:,} ({totals["bytes"]:,} compressed bytes)',
        f"- **States included ({len(included)}):** {', '.join(included) or 'None'}",
        f"- **States excluded ({len(excluded)}):** {exclusions or 'none'}",
        "",
        "Start with [`manifest.json`](manifest.json), which lists adaptive XYZ quadtree leaves "
        "with their true geometry bounds, curve counts, compressed sizes and checksum prefixes. "
        "Download the relevant `tiles/{z}/{x}/{y}.json.gz` files. Each path begins with an absolute "
        "integer longitude/latitude pair and continues as offsets from the previous vertex; "
        f"see the [tile format and build instructions]({FORMAT_URL}).",
        "",
        "## Sources and licences",
        "",
        "- U.S. Federal Highway Administration Highway Performance Monitoring System (HPMS): public domain.",
        "- U.S. Census Bureau TIGER/Line: public domain.",
        "- © OpenStreetMap contributors, [Open Database License (ODbL) 1.0]"
        "(https://opendatacommons.org/licenses/odbl/1-0/). ODbL requires attribution and "
        "share-alike for OpenStreetMap-derived data. Other data retain their source-specific terms.",
    ]
    for source in sources:
        if source["state"] not in included:
            continue
        credit = (
            f'- **{source["state"]}:** {source["source_name"]}, '
            f'[{source["layer"]}]({source["license_url"]}). {source["license_summary"]}'
        )
        if terms_url := source.get("terms_url"):
            credit += f" [Publisher terms]({terms_url})."
        lines.append(credit)
    lines.extend((
        "",
        "## Limitations",
        "",
        "These are derived data. Accuracy is not guaranteed; do not use them for navigation. "
        "Geometry is rounded to 1e-5 degrees.",
    ))
    if "CO" in included:
        lines.append(
            "Colorado's source layer is CC BY-SA 4.0. CC BY-SA 4.0 and ODbL are different "
            "share-alike licences; seek legal review before relying on the mixed dataset."
        )
    unconfirmed = [source for source in sources if source["state"] in included and not source["redistribution_grant"]]
    if unconfirmed:
        lines.extend((
            "",
            "## Licence notes",
            "",
            "The dataset owner chose to include the following sources although no explicit redistribution grant "
            "was found for them (decision of 2026-12-09). Their rights are unconfirmed; check with the publisher "
            "before relying on or redistributing these states.",
            "",
        ))
        lines.extend(f'- **{source["state"]}:** {source["source_name"]}. {source["license_summary"]}' for source in unconfirmed)
    return "\n".join(lines) + "\n"
