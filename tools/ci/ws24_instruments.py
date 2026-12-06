#!/usr/bin/env python3
"""Profile an already-running simulator process; keep only summarized evidence."""

import argparse
import json
import os
import re
import shlex
import shutil
import signal
import subprocess
import tempfile
import time
import xml.etree.ElementTree as ET
from collections import Counter
from decimal import Decimal
from pathlib import Path

XCTRACE = ("xcrun", "xctrace")
MAX_EXPORT_BYTES = 512 * 1024 * 1024
EXPORT_BUDGET = 360
MIN_FREE_BYTES = 3 * 1024 * 1024 * 1024
MEMORY_TOOLS = {
    "allocations": ("Allocations", "Statistics"),
    "allocation_libraries": ("Allocations", "Allocations List"),
    "leaks": ("Leaks", "Leaks"),
    "vm_tracker": ("VM Tracker", "Summary"),
}
MEMORY_FIELDS = {
    "persistent_bytes": ("persistent-bytes", "live-bytes"),
    "transient_bytes": ("transient-bytes",),
    "total_bytes": ("total-bytes", "total-size"),
    "persistent_count": ("count-persistent", "live-count"),
    "total_count": ("count-total", "total-count"),
    "event_count": ("count-events",),
    "virtual_bytes": ("virtual-size", "virtual-bytes", "virtual", "vsize"),
    "resident_bytes": ("resident-size", "resident-bytes", "resident", "rsdnt"),
    "dirty_bytes": ("dirty-size", "dirty-bytes", "dirty", "drt"),
    "swapped_bytes": ("swapped-size", "swap-size", "swapped-bytes", "swapped", "swap"),
}
ALLOC_TOTALS = {"All Heap & Anonymous VM", "All Heap Allocations", "All Anonymous VM", "All VM Regions"}
REGION = re.compile(r"^\s*__[A-Z0-9_]+\s+\S+(?:\s*-\s*\S+)?\s+\[(?P<sizes>[^\]]+)\].*?\bSM=\w+\b[^/]*(?P<path>/.*)$")
LIBRARY = re.compile(r"\.dylib(?:\s|$)|\.framework/|\.so(?:[.\s]|$)", re.I)


def bytes_value(value):
    match = re.fullmatch(r"\s*(\d+(?:\.\d+)?)\s*([KMGT])?(?:i?B|Bytes?)?\s*", str(value).replace(",", ""), re.I)
    if not match:
        return None
    number, unit = match.groups()
    return int(Decimal(number) * 1024 ** (" KMGT".index(unit.upper()) if unit else 0))


def field(row, *names):
    return next((row[name] for name in names if row.get(name) not in (None, "", "-")), None)


def size_field(row, *names):
    return bytes_value(field(row, *names))


def normalized(value):
    return re.sub(r"[^a-z0-9]+", "-", value.strip().lower()).strip("-")


def xml_rows(path, state):
    stack, refs, columns = [], {}, []
    state.update(nodes=0, rows=0)
    for event, elem in ET.iterparse(path, events=("start", "end")):
        tag = elem.tag.rsplit("}", 1)[-1]
        if event == "start":
            stack.append(elem)
            if tag == "node":
                state["nodes"] += 1
                refs.clear()
                columns = []
            continue
        if tag == "schema":
            columns = [
                [normalized(value) for value in (col.findtext("./{*}mnemonic"), col.findtext("./{*}name")) if value]
                for col in elem.findall("./{*}col")
            ]
        elif tag in ("row", "leak"):
            state["rows"] += 1
            row = {normalized(key): value for key, value in elem.attrib.items()}
            for index, cell in enumerate(elem):
                key = normalized(cell.tag.rsplit("}", 1)[-1])
                value = (cell.text or "").strip() or cell.get("fmt") or cell.get("name")
                if cell.get("ref"):
                    value = refs.get(cell.get("ref"), value)
                if value is not None and cell.get("id") and len(refs) < 100_000:
                    refs[cell.get("id")] = value
                if value is not None:
                    row.setdefault(key, value)
                    for name in columns[index] if index < len(columns) else ():
                        row.setdefault(name, value)
            yield row
        if len(stack) > 1 and tag in ("row", "leak", "schema", "node"):
            stack[-2].remove(elem)
        stack.pop()


def library_name(name):
    return Path(name).name.strip()


def summarize_xml(path, kind):
    state, entries, by_library, live_by_library = {}, {}, Counter(), Counter()
    parsed = count = total = unattributed = 0
    for row in xml_rows(path, state):
        library = field(row, "responsible-library", "library", "binary", "image")
        if kind in ("leaks", "allocation_libraries"):
            size = size_field(row, "size", "bytes", "allocation-size", "total-bytes", "leaked-bytes")
            if size is None and kind == "allocation_libraries":
                size = size_field(row, "persistent-bytes", "live-bytes")
            if size is None:
                continue
            parsed += 1
            total += size
            if library:
                name = library_name(library)
                by_library[name] += size
                if kind == "allocation_libraries":
                    live_size = size_field(row, "persistent-bytes", "live-bytes")
                    live = normalized(field(row, "live", "is-live", "persistent") or "")
                    if live_size is not None:
                        live_by_library[name] += live_size
                    elif live in ("true", "yes", "1", "live"):
                        live_by_library[name] += size
                    elif live in ("false", "no", "0", "freed"):
                        live_by_library[name] += 0
            else:
                unattributed += size
            if kind == "leaks":
                number = size_field(row, "count", "leak-count", "count-total")
                count += number if number is not None else 1
            continue
        if kind == "allocations":
            category = field(row, "category", "type", "allocation-category", "category-name")
            metrics = {key: size_field(row, *names) for key, names in MEMORY_FIELDS.items()
                       if key in ("persistent_bytes", "transient_bytes", "total_bytes",
                                  "persistent_count", "total_count", "event_count")}
        else:
            category = field(row, "category", "region-type", "region-name", "name", "type")
            metrics = {key: size_field(row, *names) for key, names in MEMORY_FIELDS.items()
                       if key in ("virtual_bytes", "resident_bytes", "dirty_bytes", "swapped_bytes")}
        metrics = {key: value for key, value in metrics.items() if value is not None}
        if category and metrics:
            parsed += 1
            entries[category] = metrics
    result = {"rows_exported": state.get("rows", 0), "rows_parsed": parsed}
    if not parsed:
        result["status"] = "empty_export" if state.get("nodes") and not result["rows_exported"] else "unparsed"
        return result
    result["status"] = "available" if parsed == result["rows_exported"] else "partial"
    if kind in ("leaks", "allocation_libraries"):
        result.update(bytes=total, unattributed_bytes=unattributed, bytes_by_responsible_library=dict(by_library))
        if kind == "leaks":
            result["count"] = count
        else:
            result["persistent_bytes_by_responsible_library"] = dict(live_by_library)
            if not by_library or unattributed:
                result["status"] = "partial"
    else:
        rank = ("persistent_bytes", "total_bytes") if kind == "allocations" else ("resident_bytes", "virtual_bytes")
        if kind == "allocations":
            result["aggregate_categories"] = {key: entries.pop(key) for key in sorted(ALLOC_TOTALS & entries.keys())}
        result["top_categories"] = dict(sorted(
            entries.items(), key=lambda entry: (-max(entry[1].get(k, 0) for k in rank), entry[0])
        )[:30])
    return result


def xpath_literal(value):
    if "'" not in value:
        return f"'{value}'"
    if '"' not in value:
        return f'"{value}"'
    return "concat(" + ', "\'", '.join(f"'{part}'" for part in value.split("'")) + ")"


def export_queries(toc, kind):
    track_name, detail_name = MEMORY_TOOLS[kind]
    base = "/trace-toc/run[@number='1']"
    detail = f"{base}/tracks/track[@name={xpath_literal(track_name)}]/details/detail"
    queries = [f"{detail}[@name={xpath_literal(detail_name)}]"]
    run = toc.find("./run[@number='1']") if toc is not None else None
    if run is None:
        known = {"allocations": "all-allocations-summary", "leaks": "leaks"}
        schema = known.get(kind)
        return queries + ([f"{base}/data/table[@schema='{schema}']"] if schema else [])
    for item in run.findall(f"./tracks/track[@name='{track_name}']/details/detail"):
        name = item.get("name", "")
        key = normalized(name)
        if name != detail_name and (
            (kind == "allocations" and ("statistic" in key or "summary" in key))
            or (kind == "allocation_libraries" and "allocation" in key and "list" in key)
            or (kind == "leaks" and key in ("leak", "leaked-blocks"))
            or (kind == "vm_tracker" and ("summary" in key or "snapshot" in key))
        ):
            queries.append(f"{detail}[@name={xpath_literal(name)}]")
    matches = {
        "allocations": r"allocat.*(?:summar|statistic)|(?:summar|statistic).*allocat",
        "allocation_libraries": r"allocat.*(?:list|librar)",
        "leaks": r"^(?:memory-)?leaks?(?:-list|-summary)?$",
        "vm_tracker": r"(?:vm|virtual-memory).*(?:tracker|snapshot|region.*summary)",
    }
    for table in run.findall("./data/table"):
        schema = table.get("schema", "")
        if re.search(matches[kind], normalized(schema)):
            queries.append(f"{base}/data/table[@schema={xpath_literal(schema)}]")
    return list(dict.fromkeys(queries))


def invoke(args, timeout, watch):
    with tempfile.TemporaryFile() as log:
        try:
            with subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=log,
                                  stderr=subprocess.STDOUT, start_new_session=True) as process:
                end = time.monotonic() + timeout
                problem = None
                try:
                    while process.poll() is None:
                        if time.monotonic() >= end:
                            problem = f"timed out after {timeout:.0f}s"
                            break
                        if watch.exists() and watch.stat().st_size > MAX_EXPORT_BYTES:
                            problem = "exceeded XML export size limit"
                            break
                        time.sleep(0.15)
                finally:
                    if process.poll() is None:
                        process.kill()
                        process.wait()
        except OSError as error:
            return None, str(error)
        if watch.exists() and watch.stat().st_size > MAX_EXPORT_BYTES:
            problem = "exceeded XML export size limit"
        log.seek(0, os.SEEK_END)
        log.seek(max(0, log.tell() - 2048))
        message = log.read().decode(errors="replace").strip()
        return (None if problem else process.returncode), problem or message


def export_trace(trace, scratch):
    deadline = time.monotonic() + EXPORT_BUDGET
    prefix = (*XCTRACE, "export", "--input", str(trace))
    path = scratch / "export.xml"
    code, detail = invoke((*prefix, "--toc", "--output", str(path)), 30, watch=path)
    toc, errors = None, []
    if code == 0:
        try:
            toc = ET.parse(path).getroot()
        except (ET.ParseError, OSError) as error:
            errors.append(f"TOC: {error}")
    else:
        errors.append(f"TOC: {detail}")
    evidence = {}
    for kind in ("allocations", "leaks", "vm_tracker", "allocation_libraries"):
        best = {"status": "unavailable"}
        quality = {"unavailable": 0, "unparsed": 1, "empty_export": 2, "partial": 3, "available": 4}
        attempts = []
        for query in export_queries(toc, kind)[:5]:
            timeout = min(120 if kind == "allocation_libraries" else 45, deadline - time.monotonic())
            if timeout <= 0:
                attempts.append("total export time budget exhausted")
                break
            path.unlink(missing_ok=True)
            code, detail = invoke((*prefix, "--xpath", query, "--output", str(path)), timeout, watch=path)
            if code != 0:
                attempts.append(detail)
                continue
            try:
                result = summarize_xml(path, kind)
            except (ET.ParseError, OSError) as error:
                attempts.append(str(error))
                continue
            if quality[result["status"]] > quality[best["status"]]:
                best = {**result, "xpath": query}
            if best["status"] == "available":
                break
        evidence[kind] = {**best, "export_errors": attempts}
    return evidence, errors


def vmmap_summary(text):
    by_library = {}
    footprint = re.search(r"^Physical footprint:\s*(.+)$", text, re.M | re.I)
    for line in text.splitlines():
        match = REGION.match(line)
        if not match or not LIBRARY.search(match["path"]):
            continue
        sizes = [bytes_value(value) for value in match["sizes"].split()]
        if not sizes or sizes[0] is None:
            continue
        name = library_name(re.sub(r"\s+\([^)]*\)\s*$", "", match["path"]))
        memory = by_library.setdefault(name, Counter())
        for key, value in zip(("virtual_bytes", "resident_bytes", "dirty_bytes", "swapped_bytes"), sizes):
            if value is not None:
                memory[key] += value
    return {"footprint_bytes": bytes_value(footprint[1]) if footprint else None,
            "mapped_library_bytes": {key: dict(value) for key, value in sorted(by_library.items())}}


def vmmap_snapshot(pid, elapsed):
    try:
        result = subprocess.run(("vmmap", "-w", "-interleaved", "-noCoalesce", str(pid)), capture_output=True,
                                text=True, errors="replace", timeout=20)
        if result.returncode:
            raise ValueError((result.stderr or result.stdout)[-1000:].strip() or f"exit {result.returncode}")
        data = vmmap_summary(result.stdout)
        if data["footprint_bytes"] is None and not data["mapped_library_bytes"]:
            raise ValueError("no recognized footprint or mapped library rows")
        return {"elapsed_s": round(elapsed, 1), **data}
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        return {"elapsed_s": round(elapsed, 1), "error": str(error)}


def leaks_snapshot(pid):
    try:
        result = subprocess.run(("leaks", str(pid)), capture_output=True, text=True, errors="replace", timeout=30)
        match = re.search(r"\b([\d,]+) leaks? for ([\d,]+) total leaked bytes\b", result.stdout)
        if not match or result.returncode not in (0, 1):
            raise ValueError((result.stderr or result.stdout)[-1000:].strip() or f"exit {result.returncode}")
        return {"status": "available", "count": bytes_value(match[1]), "bytes": bytes_value(match[2])}
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        return {"status": "unavailable", "error": str(error)}


def record(pid, seconds, out, scratch):
    started = time.monotonic()
    end = started + seconds
    samples, attempts = [], []
    device = os.environ.get("SIMULATOR_UDID")
    targets = [("--device", device), ()] if device else [()]
    configurations = [
        ("--instrument", "Allocations", "--instrument", "Leaks", "--instrument", "VM Tracker"),
        ("--template", "Leaks", "--instrument", "VM Tracker"),
        ("--template", "Leaks"),
        ("--template", "Allocations"),
    ]
    checkpoints = iter((started, started + seconds / 2, end))
    next_sample = next(checkpoints)
    last_trace = None
    log_path = out / "instruments-record.log"
    for config in configurations:
        for target in targets:
            trace = scratch / f"profile-{len(attempts)}.trace"
            remaining = max(1, int(end - time.monotonic() + 0.999))
            args = (*XCTRACE, "record", *target, *config, "--attach", str(pid),
                    "--time-limit", f"{remaining}s", "--output", str(trace), "--no-prompt")
            stop = None
            with log_path.open("a") as log:
                log.write(f"\n{shlex.join(args)}\n")
                log.flush()
                log_offset = log.tell()
                try:
                    process = subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=log,
                                               stderr=subprocess.STDOUT, start_new_session=True)
                except OSError as error:
                    attempts.append({"args": args[3:], "error": str(error)})
                    break
                next_disk_check = 0
                startup_check = time.monotonic() + min(60, remaining + 20)
                try:
                    while process.poll() is None:
                        now = time.monotonic()
                        if startup_check is not None and now >= startup_check:
                            with log_path.open("rb") as record_log:
                                record_log.seek(log_offset)
                                if b"starting recording" not in record_log.read(64 * 1024).lower():
                                    stop = "xctrace did not report starting the recording"
                                    break
                            startup_check = None
                        if now >= end + 120:
                            stop = "recording did not finalize in time"
                            break
                        if now >= next_disk_check:
                            if shutil.disk_usage(scratch).free < MIN_FREE_BYTES:
                                stop = "less than 3 GiB of scratch disk free"
                                break
                            next_disk_check = now + 5
                        if next_sample is not None and now >= next_sample:
                            samples.append(vmmap_snapshot(pid, now - started))
                            next_sample = next(checkpoints, None)
                        time.sleep(0.2)
                finally:
                    if process.poll() is None:
                        process.send_signal(signal.SIGINT)
                        try:
                            process.wait(timeout=20)
                        except subprocess.TimeoutExpired:
                            process.kill()
                            process.wait()
                attempts.append({"configuration": config, "explicit_simulator": bool(target),
                                 "exit_code": process.returncode, "elapsed_s": round(time.monotonic() - started, 1),
                                 "stop_reason": stop})
            if trace.exists():
                last_trace = trace
            if (not stop and process.returncode == 0 and trace.exists()) or time.monotonic() >= end:
                if next_sample is not None and time.monotonic() >= end - 1:
                    samples.append(vmmap_snapshot(pid, time.monotonic() - started))
                return last_trace, samples, attempts
            if stop == "less than 3 GiB of scratch disk free":
                break
        if stop == "less than 3 GiB of scratch disk free":
            break
    while time.monotonic() < end + 1:
        now = time.monotonic()
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            break
        except PermissionError:
            pass
        if next_sample is not None and now >= next_sample:
            samples.append(vmmap_snapshot(pid, now - started))
            next_sample = next(checkpoints, None)
        time.sleep(min(0.5, max(0, end + 1 - time.monotonic())))
    if not samples:
        samples.append(vmmap_snapshot(pid, time.monotonic() - started))
    return last_trace, samples, attempts


def profile(pid, seconds, out):
    out.mkdir(parents=True, exist_ok=True)
    (out / "instruments-record.log").write_text("")
    with tempfile.TemporaryDirectory(prefix="ws24-instruments-") as temp:
        scratch = Path(temp)
        trace, snapshots, attempts = record(pid, seconds, out, scratch)
        fallback = leaks_snapshot(pid)
        evidence, errors = export_trace(trace, scratch) if trace else ({}, ["no trace was saved"])
        for kind in MEMORY_TOOLS:
            evidence.setdefault(kind, {"status": "unavailable"})
        if evidence["leaks"]["status"] == "available":
            fallback = None
    summary = {"pid": pid, "requested_seconds": seconds, "record_attempts": attempts,
               "instruments": evidence, "export_errors": errors, "vmmap_snapshots": snapshots,
               "leaks_snapshot_fallback": fallback}
    pending = out / "instruments-summary.tmp"
    pending.write_text(json.dumps(summary, indent=2) + "\n")
    pending.replace(out / "instruments-summary.json")
    print(f"WS24 Instruments evidence: {out / 'instruments-summary.json'}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pid", type=int, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--seconds", type=int, required=True)
    args = parser.parse_args()
    if args.pid <= 0 or args.seconds <= 0:
        parser.error("--pid and --seconds must be positive")
    profile(args.pid, args.seconds, args.out)
