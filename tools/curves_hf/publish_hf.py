#!/usr/bin/env python3
import argparse
from dataclasses import dataclass
import json
import os
from pathlib import Path
import re
import sys

if __package__:
    from .dataset_card import render_card
else:
    from dataset_card import render_card


TILE_PATH = "tiles/{z}/{x}/{y}.json.gz"
TILE_FILE = re.compile(r"tiles/[0-9]+/[0-9]+/[0-9]+\.json\.gz")
TILES_PER_COMMIT = 200
OPERATION_LIMIT = 25_000


@dataclass
class UploadPlan:
    directory: Path
    tiles: list[str]
    tile_bytes: int
    card: bytes
    manifest: bytes

    @property
    def final_files(self):
        return {"README.md": self.card, "manifest.json": self.manifest}


def plan_upload(directory):
    manifest_bytes = (directory / "manifest.json").read_bytes()
    manifest = json.loads(manifest_bytes)
    if (manifest["schema"] != "rydar-curves-tiles" or manifest["version"] != 1
            or manifest["tile_path"] != TILE_PATH):
        raise ValueError("unexpected manifest format")
    index = {field: manifest["tile_fields"].index(field) for field in ("z", "x", "y", "bytes")}
    tiles = []
    tile_bytes = 0
    for row in manifest["tiles"]:
        coords = {field: row[index[field]] for field in ("z", "x", "y")}
        if any(type(value) is not int or value < 0 for value in coords.values()):
            raise ValueError("invalid tile coordinates in manifest")
        path = TILE_PATH.format(**coords)
        file = directory / path
        size = file.stat().st_size
        if not file.is_file() or size != row[index["bytes"]]:
            raise ValueError(f"tile does not match the verified manifest: {path}")
        tiles.append(path)
        tile_bytes += size
    if len(set(tiles)) != len(tiles) or len(tiles) != manifest["totals"]["tiles"]:
        raise ValueError("tile paths are duplicated or the manifest total is wrong")
    if tile_bytes != manifest["totals"]["bytes"]:
        raise ValueError("compressed tile bytes do not match the manifest total")
    if set(manifest["states"]) & set(manifest["excluded_states"]):
        raise ValueError("included and excluded manifest states overlap")
    return UploadPlan(directory, tiles, tile_bytes, render_card(manifest).encode("utf-8"), manifest_bytes)


def stale_tiles(existing, planned):
    return sorted({path for path in existing if TILE_FILE.fullmatch(path)} - set(planned))


class PublishError(Exception):
    pass


def publish(plan, repo_name, token):
    stage = "load the uploader dependency (install requirements-publish.txt)"
    try:
        os.environ.pop("HF_DEBUG", None)
        from huggingface_hub import CommitOperationAdd, CommitOperationDelete, HfApi

        stage = "authenticate and open the public dataset"
        api = HfApi(token=token)
        repo_id = f"{api.whoami()['name']}/{repo_name}"
        api.create_repo(repo_id, repo_type="dataset", exist_ok=True, private=False)
        info = api.repo_info(repo_id, repo_type="dataset", revision="main")
        if info.private or getattr(info, "gated", False):
            raise PublishError("The existing dataset is private or gated; use a public, ungated dataset.")
        head = info.sha
        print(f"Publishing dataset {repo_id}; previous revision: {head}")

        stage = "list the dataset tiles"
        existing = api.list_repo_files(repo_id, repo_type="dataset", revision=head)
        stale = stale_tiles(existing, plan.tiles)
        if len(stale) + len(plan.final_files) >= OPERATION_LIMIT:
            raise PublishError("Too many stale tiles to remove in the final commit; review the dataset first.")

        for offset in range(0, len(plan.tiles), TILES_PER_COMMIT):
            paths = plan.tiles[offset:offset + TILES_PER_COMMIT]
            end = offset + len(paths)
            stage = f"upload tiles {offset + 1:,}–{end:,}"
            result = api.create_commit(
                repo_id, repo_type="dataset", revision="main", parent_commit=head,
                commit_message=f"Upload curve tiles {offset + 1}–{end}",
                operations=[
                    CommitOperationAdd(path_in_repo=path, path_or_fileobj=str(plan.directory / path))
                    for path in paths
                ],
            )
            head = result.oid
            print(f"Uploaded {end:,}/{len(plan.tiles):,} tiles.")

        stage = "publish the manifest and dataset card and remove stale tiles"
        result = api.create_commit(
            repo_id, repo_type="dataset", revision="main", parent_commit=head,
            commit_message="Publish curve manifest and dataset card",
            operations=[CommitOperationDelete(path_in_repo=path) for path in stale] + [
                CommitOperationAdd(path_in_repo=path, path_or_fileobj=content)
                for path, content in plan.final_files.items()
            ],
        )
    except PublishError:
        raise
    except Exception as exc:
        # Remote library exception messages can contain credentials or request headers.
        raise PublishError(f"Could not {stage} ({type(exc).__name__}).") from None
    print(f"Published {repo_id} at {result.oid}; removed {len(stale):,} stale tiles.")


def main(argv=None):
    parser = argparse.ArgumentParser(description="Publish verified RydAR curve tiles to a public HF dataset.")
    parser.add_argument("--dir", required=True, type=Path, help="Verified build directory")
    parser.add_argument("--repo-name", required=True, help="Bare dataset name, without its owner")
    parser.add_argument("--dry-run", action="store_true", help="Print the upload plan without contacting HF")
    args = parser.parse_args(argv)
    name = args.repo_name
    if (not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_.-]{0,95}", name)
            or "--" in name or ".." in name or name.endswith(("-", ".", ".git"))):
        parser.error("--repo-name must be a valid bare dataset name, without its owner")

    token = os.environ.get("HF_TOKEN", "").strip() if not args.dry_run else ""
    if not args.dry_run and not token:
        print("Error: HF_TOKEN is empty or unset; set the repository secret to a Hugging Face write token.",
              file=sys.stderr)
        return 1
    try:
        plan = plan_upload(args.dir)
        if args.dry_run:
            files = plan.final_files
            byte_count = plan.tile_bytes + sum(len(content) for content in files.values())
            print(f"Dry run: dataset <owner>/{name}; {len(plan.tiles) + len(files):,} files, "
                  f"{byte_count:,} bytes. No upload.")
            print("\nDataset card preview:\n")
            print(plan.card.decode("utf-8"), end="")
        else:
            publish(plan, name, token)
    except (OSError, ValueError, KeyError, TypeError, IndexError, PublishError) as exc:
        print(f"Error: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
