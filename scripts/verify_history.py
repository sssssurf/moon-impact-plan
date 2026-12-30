"""Replay the published historical example using Git's own NUL-delimited output."""
import subprocess
import tempfile
from pathlib import Path

from verify_cli import ROOT, invoke, reasons


HISTORY_TAGS = ("v0.1.0", "v0.1.1")


def main():
    refs = [f"refs/tags/{tag}" for tag in HISTORY_TAGS]
    for ref in refs:
        found = subprocess.run(
            ["git", "rev-parse", "--verify", "--quiet", f"{ref}^{{commit}}"],
            cwd=ROOT, capture_output=True, timeout=20,
        )
        if found.returncode:
            raise SystemExit(
                f"Historical replay needs {ref}. Use a full Git clone with tags, "
                "or fetch the release tags in the existing checkout."
            )
    paths = subprocess.check_output(
        ["git", "diff", "--name-only", "--no-renames", "-z", *refs, "--"],
        cwd=ROOT, timeout=20,
    )
    baseline = ROOT / "examples/rule-audit/baseline.json"
    candidate = ROOT / "examples/rule-audit/candidate.json"

    with tempfile.TemporaryDirectory() as temporary:
        changed = Path(temporary) / "history.z"
        changed.write_bytes(paths)
        before = invoke("plan", baseline, "--changed-z", changed)
        after = invoke("plan", candidate, "--changed-z", changed)
        assert set(reasons(before)) == set(reasons(after)), (before, after)
        assert len(reasons(before)) == 5
        assert before["unmatched"] == after["unmatched"] == []

        report = invoke(
            "audit", baseline, candidate, "--require-baseline-coverage",
            "--changed-z", changed, status=4,
        )
        assert report["checked_paths"] == 8 and report["baseline_unmatched"] == [], report
        assert [(item["kind"], item["path"], item["task"]) for item in report["regressions"]] == [
            ("task_omitted", "cmd/plan/main.mbt", "cli-regression"),
            ("task_omitted", "cmd/plan/main.mbt", "archive-consumer"),
        ], report
        assert report["regressions"][0]["baseline_reason"]["watch"] == "cmd/"
        assert report["regressions"][1]["baseline_reason"]["via"] == "cli-regression"

        restored = invoke(
            "audit", candidate, baseline, "--require-baseline-coverage", "--changed-z", changed,
        )
        assert restored == {
            "version": 1, "checked_paths": 8, "regressions": [], "baseline_unmatched": [],
        }, restored

    print("Historical Git replay validated 8 paths, detected 2 omissions, and verified the repair.")


if __name__ == "__main__":
    main()
