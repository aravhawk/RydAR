#!/usr/bin/env python3
"""Render private Kaggle CPU scripts for the two bundled-Arkansas fault shards."""

import argparse
import base64
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import platform
import posixpath
import shlex
import subprocess
import tarfile
import tempfile
import time
from urllib.request import urlopen


PUBLIC = "https://raw.githubusercontent.com/aravhawk/RydAR"
SWIFT = (
    "https://download.swift.org/swift-6.2.1-release/ubuntu2404/"
    "swift-6.2.1-RELEASE/swift-6.2.1-RELEASE-ubuntu24.04.tar.gz"
)
SWIFT_SHA = "4022cb64faf7e2681c19f9b62a22fb7d9055db6194d9e4a4bef9107b6ce10946"
FIXTURES = ("fixtures/haden-rd.gpx", "fixtures/old-wire-approach.gpx")
DB = "ios/RydAR/curves.sqlite"
ASSETS = (DB, "ios/RydAR/ArkansasCounties.json", *FIXTURES)
SEEDS = {"routes": [
    ["ar-haden", ["AR"], "rural_gravel", "gravel", FIXTURES[0], {
        "forward": "43e10b846681f8a61d0eef46473024426b2f63b53bdbfd0b99e2510dc2998ebb",
        "reverse": "73f3b9102981e153fe673f6756d6b6826b4a248a5ceecf6f5687f60331b99909",
    }],
    ["ar-old-wire", ["AR"], "simulator_approach", "rural", FIXTURES[1], {
        "forward": "772e13a0f8ec02dcfa05f475629fd4f23ddadb7d43e49f7d39db015e01e886f5",
        "reverse": "510b6881e979b2bc675dd8c00264eaf8bade8a6a24d9fb591f057f360e0ac25f",
    }],
]}


def sha(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def dump(path, data):
    path.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def checked_download(url, destination, expected):
    destination.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(["curl", "--fail", "--location", "--silent", "--show-error",
                    "--retry", "3", "--output", str(destination), url], check=True)
    if sha(destination) != expected:
        raise ValueError(f"SHA-256 mismatch: {url}")


def notebook(config):
    os_release = dict(line.split("=", 1) for line in Path("/etc/os-release").read_text().splitlines() if "=" in line)
    if (os_release["ID"], os_release["VERSION_ID"].strip('"'), platform.machine()) != ("ubuntu", "24.04", "x86_64"):
        raise RuntimeError(f"unexpected runner: {os_release['PRETTY_NAME']}, {platform.machine()}")
    output = Path("/kaggle/working")
    output.mkdir(parents=True, exist_ok=True)
    started = time.monotonic()
    stats = {}
    commands = []
    with tempfile.TemporaryDirectory(prefix="ws23-") as tmp:
        stage = Path(tmp)
        repo = stage / "repo"
        repo.mkdir()
        swift = stage / "swift"
        swift.mkdir()
        archive = stage / "source.tar.gz"
        archive.write_bytes(base64.b64decode(config["archive_b64"], validate=True))
        if sha(archive) != config["archive_sha256"]:
            raise ValueError("embedded source archive SHA-256 mismatch")
        with tarfile.open(archive) as source:
            source.extractall(repo, filter="data")
        tar = stage / "swift.tar.gz"
        checked_download(SWIFT, tar, SWIFT_SHA)
        subprocess.run(["tar", "-xf", str(tar), "--strip-components=1", "-C", str(swift)], check=True)
        tar.unlink()
        swift_bin = swift / "usr/bin"
        env = {**os.environ, "PATH": f"{swift_bin}:{os.environ['PATH']}"}
        version = subprocess.check_output([str(swift_bin / "swift"), "--version"], text=True, env=env).strip()
        if "Swift version 6.2.1 " not in version:
            raise RuntimeError(f"unexpected Swift toolchain: {version}")
        stats["toolchain_seconds"] = round(time.monotonic() - started, 3)

        def run(label, args):
            commands.append(shlex.join(map(str, args)))
            print(commands[-1], flush=True)
            begin = time.monotonic()
            subprocess.run(args, cwd=repo, env=env, check=True)
            stats[label + "_seconds"] = round(time.monotonic() - begin, 3)

        before = time.monotonic()
        for file, expected in config["asset_sha256"].items():
            checked_download(f"{PUBLIC}/{config['commit']}/{file}", repo / file, expected)
        stats["assets_seconds"] = round(time.monotonic() - before, 3)
        seeds = stage / "seeds.json"
        dump(seeds, SEEDS)
        routes = stage / "routes"
        run("route_generation", ["python3", "tools/replay/corpus_routes.py", "--reference", DB, "--arkansas", DB,
                                 "--seeds", seeds, "--cache", stage / "empty-cache", "--out", routes,
                                 "--seed", "23", "--variants", "2"])
        build = stage / "build"
        run("build", ["swift", "build", "--package-path", "tools/replay", "--scratch-path", build,
                      "-c", "release", "--product", "replay", "-j", "4"])
        work = stage / "work"
        run("replay", ["python3", "tools/replay/corpus_replay.py", "--replay", build / "release/replay",
                       "--launch-only", "--drives", routes / "routes.jsonl", "--out", output / "report.json",
                       "--work", work, "--jobs", "2", "--batch-size", "2", "--fault-mode", "all",
                       "--seed", "23", "--shard", f"{config['shard']}/2", "--report-only"])
        files = {f"{path.parent.name}-{path.name}": path for path in sorted(work.glob("*/*/failure-*.jsonl"))}
        files.update({"routes.jsonl": routes / "routes.jsonl", "route-manifest.json": routes / "manifest.json"})
        for name, path in files.items():
            (output / name).write_bytes(path.read_bytes())
    dump(output / "provenance.json", {
        **{key: value for key, value in config.items() if key != "archive_b64"},
        "commands": commands, "os": os_release["PRETTY_NAME"].strip('"'), "cpu_count": os.cpu_count(),
        "python": platform.python_version(), "swift": version, "swift_url": SWIFT, "swift_sha256": SWIFT_SHA,
        **stats, "total_seconds": round(time.monotonic() - started, 3),
    })
    names = sorted([*files, "report.json", "provenance.json"])
    (output / "SHA256SUMS").write_text("".join(f"{sha(output / name)}  {name}\n" for name in names), encoding="utf-8")


def render():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ref", required=True, help="public GitHub commit, available locally")
    parser.add_argument("--out", required=True, type=Path, help="directory for the generated notebook scripts")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]

    def git(*command):
        return subprocess.check_output(["git", *command], cwd=root)

    ref = git("rev-parse", "--verify", f"{args.ref}^{{commit}}").decode().strip()
    helper = "tools/replay/corpus_kaggle.py"
    script = git("show", f"{ref}:{helper}")
    with urlopen(f"{PUBLIC}/{ref}/{helper}", timeout=30) as remote:
        if remote.read() != script:
            raise ValueError("local wrapper does not match the anonymously accessible GitHub commit")
    allow = {"tools/replay"}
    for row in git("ls-tree", "-r", ref, "tools/replay").decode().splitlines():
        record, file = row.split("\t", 1)
        if file in ("tools/replay/.gitignore", "tools/replay/corpus_route_geometry.json.gz"):
            continue
        if not record.startswith("120000 ") and not file.endswith((".swift", ".py", ".sh", ".md", ".json", ".modulemap", ".h")):
            raise ValueError(f"not a replay source: {file}")
        if record.startswith("120000 "):
            target = posixpath.normpath(posixpath.join(str(PurePosixPath(file).parent),
                                                      git("show", f"{ref}:{file}").decode()))
            if not target.startswith(("ios/RydAR/", "ios/RydARTests/", "tools/replay/")) and target != "tools/osm/swiftcheck/Sources/CryptoKit":
                raise ValueError(f"unexpected replay symlink destination: {target}")
            if target.startswith("ios/") and not target.endswith(".swift"):
                raise ValueError(f"not an iOS source: {target}")
            allow.add(target)
    allow.remove("tools/replay")
    allow.update(file for _, file in (line.split("\t", 1) for line in
                 git("ls-tree", "-r", ref, "tools/replay").decode().splitlines())
                 if file not in ("tools/replay/.gitignore", "tools/replay/corpus_route_geometry.json.gz"))
    archive = git("archive", "--format=tar.gz", ref, *sorted(allow))
    config = {
        "commit": ref, "archive_sha256": hashlib.sha256(archive).hexdigest(),
        "archive_b64": base64.b64encode(archive).decode("ascii"),
        "asset_sha256": {file: hashlib.sha256(git("show", f"{ref}:{file}")).hexdigest() for file in ASSETS},
    }
    args.out.mkdir(parents=True, exist_ok=True)
    for shard in range(2):
        prefix = f"CONFIG = {dict(config, shard=shard)!r}\n"
        (args.out / f"shard-{shard}.py").write_bytes(prefix.encode() + script)
    print(json.dumps({key: value for key, value in config.items() if key != "archive_b64"}, sort_keys=True))


if __name__ == "__main__":
    if "CONFIG" in globals():
        notebook(CONFIG)
    else:
        render()
