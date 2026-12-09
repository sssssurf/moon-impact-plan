"""Compare the planner with a slow fixed-point reference and verify witnesses."""
import json
from pathlib import Path
import random
import tempfile

from verify_cli import invoke, reasons, tasks


def matches(rule, path):
    return path.startswith(rule) if rule.endswith("/") else rule == path


def path_key(path):
    return path.encode("utf-16-be")


def reference(spec, changed):
    declarations = {task["id"]: task for task in spec["tasks"]}
    dependencies = {key: set(task["depends_on"]) for key, task in declarations.items()}
    direct = {
        key: {path for path in changed for rule in task["watches"] if matches(rule, path)}
        for key, task in declarations.items()
    }
    distances = {key: 0 for key, clues in direct.items() if clues}
    distance = 0
    while True:
        next_layer = {
            key for key, parents in dependencies.items()
            if key not in distances and parents.intersection(distances)
        }
        if not next_layer:
            break
        distance += 1
        distances.update(dict.fromkeys(next_layer, distance))

    selected = set(distances)
    while True:
        expanded = selected.union(*(dependencies[key] for key in selected))
        if selected == expanded:
            break
        selected = expanded

    stages = []
    pending = selected.copy()
    while pending:
        stage = sorted(key for key in pending if not dependencies[key].intersection(pending))
        assert stage
        pending.difference_update(stage)
        stages.append(stage)

    all_mapped = set().union(*direct.values())
    return stages, sorted(set(changed) - all_mapped, key=path_key), direct, distances, dependencies


def verify(spec, changed, report):
    stages, unmatched, direct, distances, prerequisites = reference(spec, changed)
    assert report["version"] == 1
    assert tasks(report) == stages, (spec, changed, report, stages)
    assert report["unmatched"] == unmatched
    explanation = reasons(report)
    declarations = {task["id"]: task["watches"] for task in spec["tasks"]}

    for key, reason in explanation.items():
        if direct[key]:
            assert reason["kind"] == "direct"
            assert reason["path"] == min(direct[key], key=path_key)
            eligible = [watch for watch in declarations[key] if matches(watch, reason["path"])]
            assert reason["watch"] == min(eligible, key=lambda watch: (watch.endswith("/"), len(watch)))
            continue
        if key in distances:
            assert reason["kind"] == "downstream"
            via = reason["via"]
            assert via in prerequisites[key]
            assert distances[via] + 1 == distances[key]
            assert explanation[via]["path"] == reason["path"]
            continue

        # Follow prerequisite witnesses until an affected consumer is reached.
        current = key
        for _ in explanation:
            step = explanation[current]
            assert step["kind"] == "prerequisite"
            via = step["via"]
            assert current in prerequisites[via]
            if via in distances:
                break
            current = via
        else:
            raise AssertionError(("prerequisite witness never reaches an affected task", key))


def reference_audit(base, candidate, paths):
    expected = []
    baseline_unmatched = []
    for path in sorted(set(paths), key=path_key):
        old_stages, old_unknown, _, old_affected, _ = reference(base, [path])
        stages, new_unknown, _, new_affected, _ = reference(candidate, [path])
        if old_unknown:
            baseline_unmatched.append(path)
            continue
        if new_unknown:
            expected.append(("path_uncovered", path, None))
        new_tasks = {key for stage in stages for key in stage}
        for stage in old_stages:
            for key in stage:
                if key not in old_affected:
                    continue
                if key not in new_tasks:
                    expected.append(("task_omitted", path, key))
                elif key not in new_affected:
                    expected.append(("task_downgraded", path, key))
    return expected, baseline_unmatched


def verify_audit(expected, baseline_unmatched, paths, report):
    actual = [
        (item["kind"], item["path"], item.get("task"))
        for item in report["regressions"]
    ]
    assert report["version"] == 1
    assert report["checked_paths"] == len(set(paths))
    assert actual == expected, (report, expected)
    assert report["baseline_unmatched"] == baseline_unmatched


def main():
    rng = random.Random(20261207)
    files = [f"src/{name}/{leaf}" for name in "abc" for leaf in ("x", "yz", "🔧", "\ue000")]
    rules = files + ["src/a/", "src/b/", "src/c/", "src/"]
    with tempfile.TemporaryDirectory() as temporary:
        manifest = Path(temporary) / "generated.json"
        candidate_path = Path(temporary) / "candidate.json"
        for case in range(48):
            ids = [f"task{i}" for i in range(case % 23)]
            graph = {"version": 1, "tasks": [
                {
                    "id": node,
                    "depends_on": [parent for parent in ids[:index] if rng.random() < 0.2],
                    "watches": rng.sample(rules, rng.randrange(4)),
                }
                for index, node in enumerate(ids)
            ]}
            paths = rng.choices(files + ["srcx/a/x", "other", "src/a"], k=case % 11)
            manifest.write_text(json.dumps(graph, ensure_ascii=False), encoding="utf-8")
            result = invoke("plan", manifest, "--", *paths)
            verify(graph, paths, result)

            rng.shuffle(graph["tasks"])
            for entry in graph["tasks"]:
                rng.shuffle(entry["depends_on"])
                rng.shuffle(entry["watches"])
            rng.shuffle(paths)
            manifest.write_text(json.dumps(graph, ensure_ascii=False), encoding="utf-8")
            assert invoke("plan", manifest, "--", *paths) == result, case

            candidate = {"version": 1, "tasks": [
                {**task,
                 "depends_on": [edge for edge in task["depends_on"] if rng.random() < 0.7],
                 "watches": [rule for rule in task["watches"] if rng.random() < 0.7]}
                for task in graph["tasks"]
            ]}
            candidate_path.write_text(json.dumps(candidate, ensure_ascii=False), encoding="utf-8")
            expected, baseline_unmatched = reference_audit(graph, candidate, paths)
            status = 5 if not paths or baseline_unmatched else 4 if expected else 0
            audit = invoke(
                "audit", manifest, candidate_path, "--require-baseline-coverage", "--", *paths,
                status=status,
            )
            verify_audit(expected, baseline_unmatched, paths, audit)

    print("Independent reference matched 48 DAGs, 48 input permutations, and 48 strict manifest audits.")


if __name__ == "__main__":
    main()
