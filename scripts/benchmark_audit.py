"""Compare path audit latency and require identical JSON from all CLIs."""
import argparse
import json
from pathlib import Path
from statistics import median
import subprocess
import tempfile
from time import perf_counter


def workload(mode):
    if mode == "prerequisite-heavy":
        paths = [f"src/{i:04}.mbt" for i in range(550)]
        tools = [
            {"id": f"tool-{i:04}", "depends_on": [f"tool-{i-1:04}"] if i else [], "watches": []}
            for i in range(1800)
        ]
        jobs = [
            {"id": "compile", "depends_on": [tools[-1]["id"]], "watches": paths},
            {"id": "test", "depends_on": ["compile"], "watches": []},
        ]
        changed_tool = {**tools[-1], "depends_on": [tools[-3]["id"]]}
        return tools + jobs, [*tools[:-1], changed_tool, *jobs], paths, 0

    if mode == "sparse":
        tasks = [
            {"id": "build", "depends_on": [], "watches": ["src/"]},
            {"id": "test", "depends_on": ["build"], "watches": []},
        ]
        tasks.extend({
            "id": f"unrelated-{i}", "depends_on": [], "watches": [f"elsewhere/{i}.txt"],
        } for i in range(3998))
        paths = [f"src/{'old' if i % 2 == 0 else 'new'}/{i}.mbt" for i in range(1000)]
        return tasks, [{**tasks[0], "watches": ["src/new/"]}, *tasks[1:]], paths, 1500

    if mode in ("directory-heavy", "duplicate-heavy"):
        paths = [f"src/{i:04}.mbt" for i in range(20)]
        tasks = [{"id": "build", "depends_on": [], "watches": ["src/"]}]
        tasks.extend(
            {"id": f"extra-{i}", "depends_on": [], "watches": [f"projects/{i}/src/"]}
            for i in range(3998)
        )
        tasks.append({"id": "test", "depends_on": ["build"], "watches": []})
        if mode == "duplicate-heavy":
            paths = paths[:8] * 2000
        return tasks, tasks[:-1], paths, len(set(paths))

    if mode in ("few-deep", "few-deep-mixed"):
        paths = ["src/" + "sub/" * 1050 + f"{i}.mbt" for i in range(20)]
        watches = ["src/"]
        if mode == "few-deep-mixed":
            watches.append("src/other/" + "sub/" * 1051)
        tasks = [
            {"id": "build", "depends_on": [], "watches": watches},
            {"id": "test", "depends_on": ["build"], "watches": []},
        ]
        return tasks, tasks[:1], paths, len(paths)

    if mode == "deep":
        prefix = "src/" + "/".join(f"level-{i:02d}" for i in range(72)) + "/"
        paths = [f"{prefix}{i:04}.mbt" for i in range(3000)]
        watches = ["src/", prefix]
    elif mode == "interleaved":
        paths = [f"src/{i:04}-{kind}/entry.mbt" for i in range(750) for kind in ("a", "b")]
        watches = ["src/"]
    else:
        paths = [f"src/{i:04}.mbt" for i in range(1500)]
        watches = paths if mode == "unique" else ["src/"]
    tasks = [{"id": "build", "depends_on": [], "watches": watches}]
    tasks.extend(
        {"id": f"check-{i:04}", "depends_on": ["build"], "watches": []}
        for i in range(349)
    )
    updated = tasks[:-1]
    if mode == "interleaved":
        narrow = [path.rsplit("/", 1)[0] + "/" for path in paths[1::2]]
        updated[0] = {**tasks[0], "watches": [*watches, *narrow]}
    return tasks, updated, paths, len(paths)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cli", type=Path, nargs="+", help="Built Node.js CLI files to compare")
    parser.add_argument(
        "--workload",
        choices=(
            "sparse", "repeated", "unique", "deep", "interleaved", "directory-heavy",
            "few-deep", "few-deep-mixed", "duplicate-heavy", "prerequisite-heavy",
        ),
        default="sparse",
    )
    args = parser.parse_args()
    tasks, updated, paths, expected_findings = workload(args.workload)
    distinct_paths = len(set(paths))

    with tempfile.TemporaryDirectory() as temporary:
        root = Path(temporary)
        baseline = root / "before.json"
        candidate = root / "after.json"
        changed = root / "changed.z"
        baseline.write_text(json.dumps({"version": 1, "tasks": tasks}), encoding="utf-8")
        candidate.write_text(json.dumps({"version": 1, "tasks": updated}), encoding="utf-8")
        changed.write_bytes(("".join(f"{path}\0" for path in paths)).encode("utf-8"))

        times = [[] for _ in args.cli]
        expected = None
        order = list(enumerate(args.cli))
        for trial in range(5):
            for position, cli in (order if trial % 2 == 0 else reversed(order)):
                command = ["node", str(cli), "audit", str(baseline), str(candidate),
                           "--changed-z", str(changed)]
                started = perf_counter()
                result = subprocess.run(command, capture_output=True, timeout=60)
                times[position].append(perf_counter() - started)
                assert result.returncode == (4 if expected_findings else 0), result.stderr
                assert not result.stderr, result.stderr
                if expected is None:
                    expected = result.stdout
                    report = json.loads(expected)
                    assert report["checked_paths"] == distinct_paths
                    assert len(report["regressions"]) == expected_findings
                assert result.stdout == expected, f"{cli} produced a different report"
        for cli, timings in zip(args.cli, times):
            print(f"{cli}: median {median(timings):.3f}s over {len(timings)} runs")
        print(
            f"{args.workload}: identical JSON for {distinct_paths:,} distinct paths "
            f"({len(paths):,} inputs), "
            f"{len(tasks):,} tasks, and {expected_findings:,} audit findings."
        )


if __name__ == "__main__":
    main()
