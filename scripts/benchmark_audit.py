"""Measure path audits with few selected tasks in a large declared task graph."""
import argparse
import json
from pathlib import Path
from statistics import median
import subprocess
import tempfile
from time import perf_counter


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cli", type=Path, nargs="+", help="Built Node.js CLI files to compare")
    args = parser.parse_args()

    tasks = [{"id": "build", "depends_on": [], "watches": ["src/"]}]
    tasks.append({"id": "test", "depends_on": ["build"], "watches": []})
    tasks.extend({
        "id": f"unrelated-{i}", "depends_on": [], "watches": [f"elsewhere/{i}.txt"],
    } for i in range(3998))
    paths = [f"src/{'old' if i % 2 == 0 else 'new'}/{i}.mbt" for i in range(1000)]

    with tempfile.TemporaryDirectory() as temporary:
        root = Path(temporary)
        baseline = root / "before.json"
        candidate = root / "after.json"
        changed = root / "changed.z"
        baseline.write_text(json.dumps({"version": 1, "tasks": tasks}), encoding="utf-8")
        tasks[0]["watches"] = ["src/new/"]
        candidate.write_text(json.dumps({"version": 1, "tasks": tasks}), encoding="utf-8")
        changed.write_bytes(("".join(f"{path}\0" for path in paths)).encode("utf-8"))

        times = [[] for _ in args.cli]
        expected = None
        for _ in range(5):
            for position, cli in enumerate(args.cli):
                command = ["node", str(cli), "audit", str(baseline), str(candidate),
                           "--changed-z", str(changed)]
                started = perf_counter()
                result = subprocess.run(command, capture_output=True, timeout=60)
                times[position].append(perf_counter() - started)
                assert result.returncode == 4, result.stderr
                if expected is None:
                    expected = result.stdout
                    report = json.loads(expected)
                    assert report["checked_paths"] == 1000
                    assert len(report["regressions"]) == 1500
                assert result.stdout == expected, f"{cli} produced a different report"
        for cli, timings in zip(args.cli, times):
            print(f"{cli}: median {median(timings):.3f}s over {len(timings)} runs")
        print("Identical JSON for 1,000 paths, 4,000 tasks, and 1,500 audit findings.")


if __name__ == "__main__":
    main()
