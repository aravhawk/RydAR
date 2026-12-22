import builtins
import gzip
import json
from pathlib import Path
import socket
import sys
from types import SimpleNamespace

import pytest

from curves_hf import dataset_card, publish_hf


@pytest.fixture
def output_dir(tmp_path):
    tiles = []
    for x, y in ((0, 0), (1, 0)):
        path = tmp_path / f"tiles/1/{x}/{y}.json.gz"
        path.parent.mkdir(parents=True)
        path.write_bytes(gzip.compress(b'{"synthetic":true}', mtime=0))
        tiles.append([1, x, y, 1, path.stat().st_size, "0" * 16, 0, 0, 1, 1])
    manifest = {
        "schema": "rydar-curves-tiles",
        "version": 1,
        "tile_path": publish_hf.TILE_PATH,
        "states": ["AK", "CO", "DC", "IA", "KY", "MA", "MS", "SD", "UT"],
        "excluded_states": ["AR", "NJ"],
        "totals": {"curves": 10_000_001, "tiles": 2, "bytes": sum(tile[4] for tile in tiles)},
        "tile_fields": "z x y n bytes sha256 west south east north".split(),
        "tiles": tiles,
    }
    (tmp_path / "manifest.json").write_text(json.dumps(manifest))
    (tmp_path / "report.json").write_text("{}")
    (tmp_path / "tiles/1/0/99.json.gz").write_bytes(b"not in the manifest")
    return tmp_path


def test_dataset_card_credits_only_included_states(output_dir):
    manifest = json.loads((output_dir / "manifest.json").read_bytes())
    card = dataset_card.render_card(manifest)
    assert "license: other\n" in card and "license_name: Mixed source terms" in card
    assert "license: odbl" not in card
    assert "share-alike for OpenStreetMap-derived data. Other data retain their source-specific terms." in card
    assert "10M<n<100M" in card and "10,000,001" in card
    assert "**States included (9):** AK, CO, DC, IA, KY, MA, MS, SD, UT" in card
    assert "**States excluded (2):** AR (no explicit redistribution grant), NJ (omitted by the release configuration)" in card
    assert "Arkansas GIS Office" not in card and "NJOGIS" not in card
    assert "https://www.nj.gov/njgin/edata/roads/" not in card
    assert "© OpenStreetMap contributors" in card
    assert "HPMS): public domain" in card and "TIGER/Line: public domain" in card
    for state in manifest["states"]:
        assert f"- **{state}:** " in card
    assert "Colorado's source layer is CC BY-SA 4.0" in card
    assert "different share-alike licences" in card
    assert "RydAR modified the original data" in card
    assert "GIS Data Terms of Use" in card
    assert "rounded to 1e-5 degrees" in card and "do not use them for navigation" in card

    manifest["states"] = ["AR", "NJ", "RI"]
    manifest["excluded_states"] = ["CO"]
    card = dataset_card.render_card(manifest)
    assert "**States excluded (1):** CO (omitted by the release configuration)" in card
    assert "- **AR:** Arkansas GIS Office" in card
    nj_credit = next(line for line in card.splitlines() if line.startswith("- **NJ:**"))
    assert "NJ Office of Information Technology" in nj_credit
    assert "fc3d0a95921b4026b386643eef5ff088" in nj_credit
    assert "[Publisher terms](https://www.nj.gov/njgin/edata/roads/)" in nj_credit
    assert "derived content with source acknowledgement" in nj_credit
    assert "Kentucky Transportation Cabinet" not in card
    assert "Colorado Department" not in card


def test_card_with_nothing_excluded_keeps_every_licence_caveat_visible(output_dir):
    manifest = json.loads((output_dir / "manifest.json").read_bytes())
    manifest["states"] = ["AK", "AR", "CO", "NJ", "RI"]
    manifest["excluded_states"] = []
    card = dataset_card.render_card(manifest)
    assert "**States excluded (0):** none" in card
    assert "## Licence notes" in card
    assert "2026-12-09" in card and "unconfirmed" in card
    assert "- **AR:** Arkansas GIS Office" in card and "No license stated" in card
    credits, notes = card.split("## Licence notes", 1)
    assert "- **NJ:** NJ Office of Information Technology" in credits
    assert "https://www.nj.gov/njgin/edata/roads/" in credits
    assert "- **AR:** Arkansas GIS Office" in notes and "- **NJ:**" not in notes
    assert "Colorado's source layer is CC BY-SA 4.0" in card and "different share-alike licences" in card
    assert "AK:" in card

    manifest["states"] = ["AK", "CO"]
    manifest["excluded_states"] = ["AR", "NJ"]
    assert "## Licence notes" not in dataset_card.render_card(manifest)


@pytest.mark.parametrize(("count", "category"), [
    (0, "n<1K"), (999, "n<1K"), (1_000, "1K<n<10K"), (9_999, "1K<n<10K"),
    (10_000, "10K<n<100K"), (10_000_000, "10M<n<100M"), (10**12, "n>1T"),
])
def test_size_categories(count, category):
    assert dataset_card.size_category(count) == category


def fail_unexpected(*args, **kwargs):
    pytest.fail("Unexpected external dependency")


def test_dry_run_does_not_import_hub_or_make_network_calls(output_dir, monkeypatch, capsys):
    original_import = builtins.__import__

    def guarded_import(name, *args, **kwargs):
        if name.split(".")[0] == "huggingface_hub":
            fail_unexpected()
        return original_import(name, *args, **kwargs)

    monkeypatch.delenv("HF_TOKEN", raising=False)
    monkeypatch.setattr(builtins, "__import__", guarded_import)
    monkeypatch.setattr(socket, "socket", fail_unexpected)
    assert publish_hf.main(["--dir", str(output_dir), "--repo-name", "rydar-curves", "--dry-run"]) == 0
    result = capsys.readouterr()
    assert "dataset <owner>/rydar-curves; 4 files" in result.out
    assert "No upload." in result.out and "Dataset card preview:" in result.out
    assert "license: other" in result.out and not result.err


def test_stale_tile_detection_ignores_non_tile_paths():
    assert publish_hf.stale_tiles(
        ["tiles/9/8/7.json.gz", "tiles/2/3/1.json.gz", "manifest.json", "tiles/README.md",
         "tiles/3/2/1.json.gz.old", "tiles/5/4/3.json.gz"],
        ["tiles/9/8/7.json.gz", "tiles/1/0/1.json.gz"],
    ) == ["tiles/2/3/1.json.gz", "tiles/5/4/3.json.gz"]


def test_upload_plan_publishes_card_and_manifest_last(output_dir, monkeypatch, capsys):
    commits = []
    dummy_credential = "synthetic-test-credential"

    class Api:
        def __init__(self, token):
            assert token == dummy_credential

        def whoami(self):
            return {"name": "token-owner"}

        def create_repo(self, repo_id, **kwargs):
            assert repo_id == "token-owner/rydar-curves"
            assert kwargs == {"repo_type": "dataset", "exist_ok": True, "private": False}

        def repo_info(self, repo_id, **kwargs):
            assert repo_id == "token-owner/rydar-curves"
            return SimpleNamespace(sha="start", private=False, gated=False)

        def list_repo_files(self, repo_id, **kwargs):
            assert repo_id == "token-owner/rydar-curves"
            assert kwargs["revision"] == "start"
            return ["tiles/1/0/0.json.gz", "tiles/2/2/2.json.gz", "README.md"]

        def create_commit(self, repo_id, *, operations, parent_commit, **kwargs):
            assert repo_id == "token-owner/rydar-curves"
            assert kwargs["repo_type"] == "dataset" and kwargs["revision"] == "main"
            assert parent_commit == (f"commit-{len(commits)}" if commits else "start")
            commits.append(operations)
            return SimpleNamespace(oid=f"commit-{len(commits)}")

    monkeypatch.setitem(sys.modules, "huggingface_hub", SimpleNamespace(
        HfApi=Api, CommitOperationAdd=SimpleNamespace, CommitOperationDelete=SimpleNamespace))
    monkeypatch.setenv("HF_TOKEN", dummy_credential)
    monkeypatch.setattr(publish_hf, "TILES_PER_COMMIT", 1)
    assert publish_hf.main(["--dir", str(output_dir), "--repo-name", "rydar-curves"]) == 0
    assert [[op.path_in_repo for op in commit] for commit in commits] == [
        ["tiles/1/0/0.json.gz"], ["tiles/1/1/0.json.gz"], ["tiles/2/2/2.json.gz", "README.md", "manifest.json"],
    ]
    for commit in commits[:2]:
        op = commit[0]
        assert Path(op.path_or_fileobj) == output_dir / op.path_in_repo
    stale, card, manifest = commits[-1]
    assert not hasattr(stale, "path_or_fileobj")
    assert b"license: other" in card.path_or_fileobj
    assert manifest.path_or_fileobj == (output_dir / "manifest.json").read_bytes()
    result = capsys.readouterr()
    assert dummy_credential not in result.out + result.err
    assert "removed 1 stale tiles" in result.out and not result.err


@pytest.mark.parametrize("token", [None, "", "   "])
def test_missing_token_error(output_dir, monkeypatch, capsys, token):
    if token is None:
        monkeypatch.delenv("HF_TOKEN", raising=False)
    else:
        monkeypatch.setenv("HF_TOKEN", token)
    monkeypatch.setattr(publish_hf, "publish", fail_unexpected)
    assert publish_hf.main(["--dir", str(output_dir), "--repo-name", "rydar-curves"]) == 1
    assert "HF_TOKEN is empty or unset" in capsys.readouterr().err


def test_hub_errors_do_not_print_the_token(output_dir, monkeypatch, capsys):
    dummy_credential = "synthetic-test-credential"

    def fail_auth(token):
        raise RuntimeError(f"credential: {token}")

    monkeypatch.setenv("HF_TOKEN", dummy_credential)
    monkeypatch.setitem(sys.modules, "huggingface_hub", SimpleNamespace(
        HfApi=fail_auth, CommitOperationAdd=fail_unexpected, CommitOperationDelete=fail_unexpected))
    assert publish_hf.main(["--dir", str(output_dir), "--repo-name", "rydar-curves"]) == 1
    result = capsys.readouterr()
    assert "Could not authenticate" in result.err
    assert dummy_credential not in result.out + result.err


@pytest.mark.parametrize("replacement", [None, b"wrong size"])
def test_dry_run_rejects_a_missing_or_wrong_size_tile(output_dir, capsys, replacement):
    path = output_dir / "tiles/1/0/0.json.gz"
    if replacement is None:
        path.unlink()
    else:
        path.write_bytes(replacement)
    assert publish_hf.main(["--dir", str(output_dir), "--repo-name", "rydar-curves", "--dry-run"]) == 1
    assert "0.json.gz" in capsys.readouterr().err
