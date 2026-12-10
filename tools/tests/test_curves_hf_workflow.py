import json
from pathlib import Path
import re
import subprocess
import sys

import pytest


WORKFLOW = Path(__file__).resolve().parents[2] / ".github/workflows/publish-curves-hf.yml"


@pytest.fixture(scope="module")
def workflow():
    try:
        import yaml
    except ImportError:
        # Ruby and its standard YAML parser are preinstalled on the CI Ubuntu image.
        parsed = subprocess.check_output(
            ["ruby", "-ryaml", "-rjson", "-e", "puts JSON.generate(YAML.safe_load_file(ARGV.fetch(0)))", str(WORKFLOW)],
            text=True,
        )
        return json.loads(parsed)
    return yaml.safe_load(WORKFLOW.read_text())


def steps_by_name(workflow):
    return {step["name"]: step for step in workflow["jobs"]["publish"]["steps"] if "name" in step}


def test_only_manual_ubuntu_workflow(workflow):
    assert list(workflow["on"]) == ["workflow_dispatch"]
    inputs = workflow["on"]["workflow_dispatch"]["inputs"]
    assert inputs["dry_run"]["type"] == "boolean"
    assert inputs["dry_run"]["default"] is True
    assert inputs["exclude_states"]["default"] == ""
    assert inputs["hf_repo_name"]["default"] == "rydar-curves"
    assert workflow["permissions"] == {"contents": "read"}
    assert workflow["concurrency"]["group"]
    for job in workflow["jobs"].values():
        assert job["runs-on"] == "ubuntu-24.04"
        assert job["timeout-minutes"] > 0
    assert "macos" not in WORKFLOW.read_text().lower()


def test_secret_only_available_to_non_dry_run_uploader(workflow):
    raw = WORKFLOW.read_text()
    steps = steps_by_name(workflow)
    upload = steps["Publish to Hugging Face"]
    assert upload["if"] == "${{ !inputs.dry_run }}"
    assert upload["env"]["HF_TOKEN"] == "${{ secrets.HF_TOKEN }}"
    assert raw.count("HF_TOKEN") == 2
    assert re.findall(r"\$\{\{\s*secrets\.[^}]+}}", raw) == ["${{ secrets.HF_TOKEN }}"]
    assert "echo" not in upload["run"]
    assert "publish_hf.py" in upload["run"]
    assert steps["Install Hugging Face uploader"]["if"] == upload["if"]
    for step in steps.values():
        assert "${{" not in step.get("run", "")


def test_build_steps_and_only_report_files_in_artifact(workflow):
    steps = steps_by_name(workflow)
    assert "bash tools/ci/fetch_us_rydu.sh" in steps["Fetch and verify the pinned nationwide RYDU"]["run"]
    assert "decode_rydu.sh" in steps["Decode curves"]["run"]
    build = steps["Build and verify tiles"]
    assert build["env"]["EXCLUDE_STATES"] == "${{ inputs.exclude_states }}"
    assert '--exclude "$EXCLUDE_STATES"' in build["run"]
    assert "--arkansas-dir data/arkansas-public-map" in build["run"]
    assert "--verify" in build["run"]
    artifact = steps["Save build report and manifest"]
    assert artifact["uses"] == "actions/upload-artifact@v4"
    assert [Path(path).name for path in artifact["with"]["path"].splitlines()] == ["report.json", "manifest.json"]
    assert "if" not in artifact


@pytest.mark.parametrize(("exclude", "repo_name", "valid"), [
    ("AR,NJ", "rydar-curves", True), (" ar, NJ ", "curve_set.v2", True), ("", "curves", True),
    ("AR; true", "rydar-curves", False), ("AR\nNJ", "rydar-curves", False),
    ("$(echo AR)", "rydar-curves", False), ("AR,NJ", "owner/rydar-curves", False),
])
def test_workflow_validates_inputs_safely(workflow, exclude, repo_name, valid):
    result = subprocess.run(
        ["bash", "-e", "-c", steps_by_name(workflow)["Validate release inputs"]["run"]],
        env={"EXCLUDE_STATES": exclude, "HF_REPO_NAME": repo_name},
        capture_output=True, text=True,
    )
    assert (result.returncode == 0) is valid
    if not valid:
        assert result.stdout.startswith("::error::")


@pytest.mark.parametrize(("raw", "normalized"), [("", ""), ("AR,NJ", "AR,NJ"), (" ar , NJ ", "ar,NJ")])
def test_blank_exclusion_reaches_the_builder_as_an_empty_list(workflow, raw, normalized):
    run = steps_by_name(workflow)["Build and verify tiles"]["run"]
    first = run.splitlines()[0].replace("python ", f"{sys.executable} ", 1)
    result = subprocess.run(["bash", "-e", "-c", first + '\nprintf "%s" "$EXCLUDE_STATES"'],
                            env={"EXCLUDE_STATES": raw}, capture_output=True, text=True, check=True)
    assert result.stdout == normalized
    sys.path.insert(0, str(WORKFLOW.parents[2] / "tools/curves_hf"))
    from build_tiles import state_list
    assert state_list(result.stdout) == sorted({code for code in normalized.upper().split(",") if code})


def test_workflow_measurement_summary(workflow, tmp_path, monkeypatch):
    output = tmp_path / "rydar-curve-tiles"
    output.mkdir()
    manifest = output / "manifest.json"
    manifest.write_text(json.dumps({
        "tile_fields": ["n", "bytes"],
        "tiles": [[1, 10], [3, 30], [2, 20]],
        "totals": {"tiles": 3, "bytes": 60, "curves": 6},
        "excluded_states": ["AR", "NJ"],
    }))
    summary = tmp_path / "summary"
    monkeypatch.setenv("RUNNER_TEMP", str(tmp_path))
    monkeypatch.setenv("GITHUB_STEP_SUMMARY", str(summary))
    subprocess.run(["bash", "-e", "-c", steps_by_name(workflow)["Summarize verified build"]["run"]], check=True)
    content = summary.read_text()
    for label, value in (
        ("Tiles", 3), ("Curves", 6), ("Compressed tile bytes", 60), ("Tile p50 (bytes)", 20),
        ("Tile p95 (bytes)", 30), ("Tile maximum (bytes)", 30), ("Manifest bytes", manifest.stat().st_size),
    ):
        assert f"| {label} | {value} |" in content
