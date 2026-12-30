"""Replay the historical example from Git or the checked source snapshot."""
import argparse
import json
import subprocess
import tempfile
from pathlib import Path

from verify_cli import ROOT, invoke, reasons


HISTORY_TAGS = ("v0.1.0", "v0.1.1")


def git_paths():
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
    return subprocess.check_output(
        ["git", "diff", "--name-only", "--no-renames", "-z", *refs, "--"],
        cwd=ROOT, timeout=20,
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--snapshot", action="store_true", help="Use the bundled paths without Git tags")
    args = parser.parse_args()
    example = ROOT / "examples/rule-audit"
    names = json.loads((example / "history.json").read_text(encoding="utf-8"))
    snapshot = b"".join(name.encode("utf-8") + b"\0" for name in names)
    if args.snapshot:
        paths = snapshot
        source = "Bundled snapshot"
    else:
        paths = git_paths()
        if paths != snapshot:
            raise SystemExit("Bundled history.json differs from git diff -z between the two release tags.")
        source = "Historical Git replay"
    baseline = example / "baseline.json"
    candidate = example / "candidate.json"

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

    print(f"{source} validated 8 paths, detected 2 omissions, and verified the repair.")


if __name__ == "__main__":
    main()
