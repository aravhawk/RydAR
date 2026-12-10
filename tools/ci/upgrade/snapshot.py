"""Capture only fixture preferences and database rows from the test simulator."""

import json
from pathlib import Path
import plistlib
import sqlite3
import subprocess
import sys

BUNDLE = "org.rydar.app"
PREFS = {"rydar.onboardingComplete": True, "rydar.uploadOptIn": False,
         "rydar.units": "metric", "rydar.tread": "Not sure"}
KEYS = {"trips": "id", "trip_passes": "id", "approach_memory": "context_key",
        "curve_memory": "curve_id", "driver_profile": "id"}


def container(udid, kind):
    return Path(subprocess.check_output(
        ["xcrun", "simctl", "get_app_container", udid, BUNDLE, kind], text=True
    ).strip())


def capture(udid, path):
    data = container(udid, "data")
    info = plistlib.loads((container(udid, "app") / "Info.plist").read_bytes())
    prefs = plistlib.loads((data / f"Library/Preferences/{BUNDLE}.plist").read_bytes())
    db_path = data / "Library/Application Support/RydAR/passlog.sqlite"
    with sqlite3.connect(f"{db_path.as_uri()}?mode=ro", uri=True) as db:
        db.row_factory = sqlite3.Row
        tables = {row[0] for row in db.execute("SELECT name FROM sqlite_master WHERE type = 'table'")}
        snapshot = {
            "version": info["CFBundleShortVersionString"],
            "build": info["CFBundleVersion"],
            "bundle": info["CFBundleIdentifier"],
            "simulator": udid,
            "data_uuid": data.name,
            "preferences": {key: prefs.get(key) for key in PREFS},
            "schema": db.execute("PRAGMA user_version").fetchone()[0],
            "integrity": db.execute("PRAGMA integrity_check").fetchone()[0],
            "foreign_keys": [list(row) for row in db.execute("PRAGMA foreign_key_check")],
            "rows": {
                table: {row[key]: dict(row) for row in db.execute(f"SELECT * FROM {table}")}
                for table, key in KEYS.items()
                if table in tables
            },
        }
    path.write_text(json.dumps(snapshot, indent=2, sort_keys=True) + "\n")


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def validate(snapshot, version, build):
    require((snapshot["version"], snapshot["build"], snapshot["bundle"]) == (version, build, BUNDLE),
            f"Expected installed {BUNDLE} version {version} build {build}")
    require(snapshot["schema"] == 1 and snapshot["integrity"] == "ok" and not snapshot["foreign_keys"],
            "Bad fixture database schema or integrity")
    require(snapshot["preferences"] == PREFS, f"Unexpected preferences: {snapshot['preferences']}")


def validate_seed(before, version="1.0.0", build="5"):
    validate(before, version, build)
    for table in ("trips", "trip_passes", "approach_memory", "curve_memory"):
        require(before["rows"].get(table), f"v1 fixture left {table} missing or empty")
    require(any(row["curve_id"] == "007-2-3" and row["spoke"] == 1
                for row in before["rows"]["trip_passes"].values()),
            "v1 fixture did not record the warned Old Wire pass")


def compare(before, after, version="1.0.0", build="5"):
    validate_seed(before, version, build)
    validate(after, "2.0.1", "9")
    require(before["simulator"] == after["simulator"], "The before and after samples came from different simulators")
    require(set(KEYS) <= set(after["rows"]), "The updated app did not open all v2 history tables")
    for table, rows in before["rows"].items():
        for identifier, row in rows.items():
            updated = after["rows"][table].get(identifier)
            require(updated is not None and all(updated.get(key) == value for key, value in row.items()),
                    f"Installed update lost or changed fixture row {table}/{identifier}")
    require(set(after["rows"]["trips"]) > set(before["rows"]["trips"]), "Updated app did not write a new trip")
    if before["data_uuid"] != after["data_uuid"]:
        print("CoreSimulator rotated the data path; the existing rows and preferences survived")
    print("Verified unchanged preferences and fixture rows, and a new v2 trip, on the same simulator")


if __name__ == "__main__":
    command, *args = sys.argv[1:]
    if command == "capture":
        capture(args[0], Path(args[1]))
    elif command == "validate-seed":
        validate_seed(json.loads(Path(args[0]).read_text()), *args[1:])
    elif command == "compare":
        compare(*(json.loads(Path(arg).read_text()) for arg in args[:2]), *args[2:])
    else:
        raise SystemExit(f"Unknown command: {command}")
