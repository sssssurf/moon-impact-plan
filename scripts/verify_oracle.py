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


def declared_watches(spec):
    return {task["id"]: task["watches"] for task in spec["tasks"]}


def verify_affected_reason(task, path, reason, watches, distances, dependencies):
    assert reason["path"] == path, reason
    if distances[task] == 0:
        eligible = [watch for watch in watches[task] if matches(watch, path)]
        assert reason["kind"] == "direct", reason
        assert reason["watch"] == min(eligible, key=lambda watch: (watch.endswith("/"), len(watch)))
    else:
        assert reason["kind"] == "downstream", reason
        via = reason["via"]
        assert via in dependencies[task] and via in distances, reason
        assert distances[via] + 1 == distances[task], reason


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
    watches = declared_watches(spec)

    for key, reason in explanation.items():
        if key in distances:
            if direct[key]:
                path = min(direct[key], key=path_key)
            else:
                path = explanation[reason["via"]]["path"]
            verify_affected_reason(key, path, reason, watches, distances, prerequisites)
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
    evidence = {}
    for path in sorted(set(paths), key=path_key):
        old_stages, old_unknown, _, old_affected, old_edges = reference(base, [path])
        stages, new_unknown, _, new_affected, new_edges = reference(candidate, [path])
        if old_unknown:
            baseline_unmatched.append(path)
            continue
        if new_unknown:
            expected.append(("path_uncovered", path, None))
        new_tasks = {key for stage in stages for key in stage}
        evidence[path] = old_affected, old_edges, new_tasks, new_edges
        for stage in old_stages:
            for key in stage:
                if key not in old_affected:
                    continue
                if key not in new_tasks:
                    expected.append(("task_omitted", path, key))
                elif key not in new_affected:
                    expected.append(("task_downgraded", path, key))
    return expected, baseline_unmatched, evidence


def verify_audit(base, expectation, paths, report):
    expected, baseline_unmatched, evidence = expectation
    actual = [
        (item["kind"], item["path"], item.get("task"))
        for item in report["regressions"]
    ]
    assert report["version"] == 1
    assert report["checked_paths"] == len(set(paths))
    assert actual == expected, (report, expected)
    assert report["baseline_unmatched"] == baseline_unmatched
    watches = declared_watches(base)
    for item in report["regressions"]:
        if item["kind"] == "path_uncovered":
            continue
        path, task = item["path"], item["task"]
        old_affected, old_edges, new_tasks, new_edges = evidence[path]
        verify_affected_reason(task, path, item["baseline_reason"], watches, old_affected, old_edges)
        if item["kind"] == "task_downgraded":
            candidate_reason = item["candidate_reason"]
            assert candidate_reason["kind"] == "prerequisite", candidate_reason
            via = candidate_reason["via"]
            assert via in new_tasks and task in new_edges[via], candidate_reason


def verify_shared_rules(manifest, candidate_path):
    graph = {"version": 1, "tasks": [
        {"id": "compile", "depends_on": [], "watches": ["src/", "src/a/000.mbt"]},
        {"id": "lint", "depends_on": [], "watches": ["src/"]},
        {"id": "test", "depends_on": ["compile"], "watches": ["src/z/"]},
    ]}
    candidate = {"version": 1, "tasks": [
        {**graph["tasks"][0], "watches": ["src/z/"]}, *graph["tasks"][1:],
    ]}
    manifest.write_text(json.dumps(graph), encoding="utf-8")
    candidate_path.write_text(json.dumps(candidate), encoding="utf-8")
    for size in (63, 64, 128):
        paths = [f"src/a/{i:03}.mbt" for i in reversed(range(size - 2))]
        paths.extend(["src/z/test.mbt", "src/a/000.mbt", "other"])
        verify(graph, paths, invoke("plan", manifest, "--reject-unmatched", "--", *paths, status=3))
        audit = invoke(
            "audit", manifest, candidate_path, "--require-baseline-coverage", "--", *paths, status=5,
        )
        verify_audit(graph, reference_audit(graph, candidate, paths), paths, audit)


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
            expectation = reference_audit(graph, candidate, paths)
            expected, baseline_unmatched, _ = expectation
            status = 5 if not paths or baseline_unmatched else 4 if expected else 0
            audit = invoke(
                "audit", manifest, candidate_path, "--require-baseline-coverage", "--", *paths,
                status=status,
            )
            verify_audit(graph, expectation, paths, audit)
        verify_shared_rules(manifest, candidate_path)

    print("Independent reference matched 48 DAGs, 48 input permutations, and 48 strict manifest audits.")
    print("Shared-rule plans and audits matched for 63, 64 and 128 distinct paths.")


if __name__ == "__main__":
    main()
