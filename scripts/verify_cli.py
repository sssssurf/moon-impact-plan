"""Exercise the built CLI with explicit paths and real git -z bytes."""
import json
from pathlib import Path
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "_build/js/debug/build/cmd/plan/plan.js"
MANIFEST = ROOT / "examples/monorepo.json"


def invoke(*args, status=0):
    result = subprocess.run(
        ["node", str(CLI), *map(str, args)],
        cwd=ROOT, capture_output=True, encoding="utf-8", timeout=15,
    )
    assert result.returncode == status, result
    if status == 2:
        assert result.stdout == "", result
        return json.loads(result.stderr)
    assert result.stderr == "", result
    return json.loads(result.stdout)


def tasks(plan):
    return [[entry["task"] for entry in stage] for stage in plan["stages"]]


def reasons(plan):
    return {entry["task"]: entry["reason"] for stage in plan["stages"] for entry in stage}


def git(directory, *args):
    return subprocess.run(
        ["git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.test", *args],
        cwd=directory, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        check=True, timeout=15,
    ).stdout


def test_real_rename(directory):
    repo = directory / "git demo"
    repo.mkdir()
    git(repo, "init", "-q")
    source = repo / "libs/contracts/契约 v1.json"
    target = repo / "docs/契约 v1.json"
    source.parent.mkdir(parents=True)
    target.parent.mkdir()
    source.write_text('{"version": 1}\n', encoding="utf-8")
    git(repo, "add", ".")
    git(repo, "commit", "--no-gpg-sign", "-qm", "Initial contract")
    git(repo, "mv", "libs/contracts/契约 v1.json", "docs/契约 v1.json")
    listing = directory / "paths.z"
    listing.write_bytes(git(repo, "diff", "--cached", "--name-only", "--no-renames", "-z"))
    report = invoke("plan", MANIFEST, "--changed-z", listing)
    assert report["unmatched"] == [], report
    assert tasks(report) == [["contracts", "docs"], ["api", "web"], ["api-schema", "integration"]]
    assert reasons(report)["contracts"]["path"] == "libs/contracts/契约 v1.json"
    assert reasons(report)["docs"]["path"] == "docs/契约 v1.json"


def test_rule_audit(directory):
    baseline = ROOT / "examples/rule-audit/baseline.json"
    candidate = ROOT / "examples/rule-audit/candidate.json"
    source = "cmd/plan/main.mbt"
    reference = "scripts/verify_cli.py"
    changed = directory / "audit.z"
    changed.write_bytes(f"{reference}\0{source}\0{source}\0".encode())

    before = invoke("plan", baseline, "--", source, reference)
    after = invoke("plan", candidate, "--", source, reference)
    assert set(reasons(before)) == set(reasons(after)), (before, after)
    assert before["unmatched"] == after["unmatched"] == []

    audit = invoke("audit", baseline, candidate, "--changed-z", changed, status=4)
    assert audit == {
        "version": 1,
        "checked_paths": 2,
        "regressions": [
            {
                "kind": "task_omitted", "path": source, "task": "cli-regression",
                "baseline_reason": {"kind": "direct", "path": source, "watch": "cmd/"},
            },
            {
                "kind": "task_omitted", "path": source, "task": "archive-consumer",
                "baseline_reason": {"kind": "downstream", "via": "cli-regression", "path": source},
            },
        ],
    }, audit
    assert invoke("audit", candidate, baseline, "--", source) == {
        "version": 1, "checked_paths": 1, "regressions": [],
    }
    error = invoke("audit", baseline, candidate, "--", "../outside", status=2)
    assert error["error"] == "invalid_input" and error["input"] == "changed_paths", error
    cycle = ROOT / "examples/cycle.json"
    for before, after, side in ((cycle, candidate, "baseline"), (baseline, cycle, "candidate")):
        error = invoke("audit", before, after, "--", source, status=2)
        assert error == {
            "version": 1, "error": "cycle", "cycle": ["publish", "test", "publish"], "input": side,
        }, error
    missing = invoke("audit", baseline, directory / "missing.json", "--", source, status=2)
    assert missing["error"] == "invalid_input" and missing["input"] == "candidate", missing
    changed.write_bytes(b"missing nul")
    malformed = invoke("audit", baseline, candidate, "--changed-z", changed, status=2)
    assert malformed["error"] == "invalid_input" and malformed["input"] == "changed_paths", malformed
    strict = invoke(
        "audit", baseline, candidate, "--require-baseline-coverage", "--",
        "nowhere", source, "nowhere", status=5,
    )
    assert strict["checked_paths"] == 2 and strict["baseline_unmatched"] == ["nowhere"]
    assert strict["regressions"] == audit["regressions"], strict
    empty = invoke("audit", baseline, candidate, "--require-baseline-coverage", "--", status=5)
    assert empty == {"version": 1, "checked_paths": 0, "regressions": [], "baseline_unmatched": []}
    strict_loss = invoke(
        "audit", baseline, candidate, "--require-baseline-coverage", "--", source, status=4,
    )
    assert strict_loss["baseline_unmatched"] == []


def main():
    help_text = subprocess.check_output(["node", str(CLI), "--help"], encoding="utf-8", timeout=15)
    assert "4 audit regressions" in help_text and "5 incomplete baseline coverage" in help_text
    example = invoke("plan", MANIFEST, "--", "apps/api/登录 handler.mbt")
    assert tasks(example) == [["contracts"], ["api", "web"], ["api-schema", "integration"]]
    api_reasons = reasons(example)
    assert api_reasons["contracts"] == {"kind": "prerequisite", "via": "api"}
    assert api_reasons["web"] == {"kind": "prerequisite", "via": "integration"}
    assert api_reasons["api"] == {
        "kind": "direct", "path": "apps/api/登录 handler.mbt", "watch": "apps/api/",
    }

    docs = invoke("plan", MANIFEST, "--", "README.md")
    assert tasks(docs) == [["docs"]]
    assert tasks(invoke("plan", MANIFEST, "--")) == []
    strict = invoke("plan", MANIFEST, "--reject-unmatched", "--", "other/file", status=3)
    assert strict == {"version": 1, "stages": [], "unmatched": ["other/file"]}

    cycle = invoke("plan", ROOT / "examples/cycle.json", "--", status=2)
    assert cycle == {"version": 1, "error": "cycle", "cycle": ["publish", "test", "publish"]}
    for args in [("../outside",), ("",), ("apps//api",)]:
        assert invoke("plan", MANIFEST, "--", *args, status=2)["error"] == "invalid_input"

    with tempfile.TemporaryDirectory() as temp:
        directory = Path(temp)
        test_rule_audit(directory)
        missing = directory / "missing.json"
        oversized = directory / "oversized.json"
        with oversized.open("wb") as stream:
            stream.truncate(8 * 1024 * 1024 + 1)
        for path in (missing, directory, oversized):
            error = invoke("plan", path, "--", status=2)
            assert error["error"] == "invalid_input", error
            assert error["message"].startswith("cannot read a stable regular file"), error
            error = invoke("plan", MANIFEST, "--changed-z", path, status=2)
            assert error["error"] == "invalid_input", error
            assert error["message"].startswith("cannot read a stable regular file"), error

        test_real_rename(directory)
        changed = directory / "special.z"
        changed.write_bytes(b"")
        assert tasks(invoke("plan", MANIFEST, "--changed-z", changed)) == []
        changed.write_bytes("apps/api/a\nb\0".encode("utf-8"))
        report = invoke("plan", MANIFEST, "--changed-z", changed)
        assert reasons(report)["api"]["path"] == "apps/api/a\nb"
        changed.write_bytes(b"\xef\xbb\xbfREADME.md\0")
        assert invoke("plan", MANIFEST, "--changed-z", changed)["unmatched"] == ["\ufeffREADME.md"]

        bom_manifest = directory / "graph.json"
        bom_manifest.write_bytes(b"\xef\xbb\xbf" + MANIFEST.read_bytes())
        assert tasks(invoke("plan", bom_manifest, "--", "README.md")) == [["docs"]]
        for data in [b"missing-nul", b"\xff\0", b"empty\0\0"]:
            changed.write_bytes(data)
            result = invoke("plan", MANIFEST, "--changed-z", changed, status=2)
            assert result["error"] == "invalid_input", result

        for data in (b"\0", b"\0README.md\0", b"README.md\0\0other\0", b"\0" * (8 * 1024 * 1024)):
            changed.write_bytes(data)
            error = invoke("audit", MANIFEST, MANIFEST, "--changed-z", changed, status=2)
            assert error == {
                "version": 1, "error": "invalid_input", "input": "changed_paths",
                "message": 'invalid changed path ""',
            }, error

    print("CLI examples passed, including a real Git rename, error exits, and UTF-8 path cases.")


if __name__ == "__main__":
    main()
