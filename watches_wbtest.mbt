///|
test "match exact files and whole directories once per changed path" {
  let graph = Graph::new([
    { id: "a", depends_on: [], watches: ["lib/", "lib/exact", "lib/"], },
    { id: "b", depends_on: [], watches: ["lib/tools/"], },
  ])
  let (hits, unmatched) = graph.watches.match_paths([
    "library/x", "lib/tools/中文", "lib/exact", "library/x", "lib",
  ])
  assert_true(hits.get(0) is Some({ path: "lib/exact", watch: "lib/exact", }))
  assert_true(
    hits.get(1) is Some({ path: "lib/tools/中文", watch: "lib/tools/", }),
  )
  assert_true(unmatched == ["lib", "library/x"])
}

///|
test "unmatched is reported per path even after a task is selected" {
  let graph = Graph::new([{ id: "a", depends_on: [], watches: ["src/"], }])
  let (_, unmatched) = graph.watches.match_paths(["src/a", "src/b", "docs/a"])
  assert_true(unmatched == ["docs/a"])
}

///|
test "a shared rule keeps its first witness and later paths can select new tasks" {
  let graph = Graph::new([
    { id: "a", depends_on: [], watches: ["src/", "src/a"], },
    { id: "b", depends_on: [], watches: ["src/"], },
    { id: "c", depends_on: [], watches: ["src/z/"], },
  ])
  let paths = Array::makei(70, i => "src/main/" + i.to_string())
  paths.push("src/z/main")
  paths.push("src/a")
  paths.push("unknown")
  let plan = graph.plan(paths)
  assert_eq(plan.unmatched, ["unknown"])
  assert_true(plan.stages[0][0].reason is Direct("src/a", "src/a"))
  assert_true(plan.stages[0][1].reason is Direct("src/a", "src/"))
  assert_true(plan.stages[0][2].reason is Direct("src/z/main", "src/z/"))
  let next = graph.plan(["src/new", "src/other"])
  assert_true(next.stages[0][1].reason is Direct("src/new", "src/"))
}

///|
test "directory matching follows nonterminal Unicode components and excludes the directory itself" {
  let graph = Graph::new([
    { id: "deep", depends_on: [], watches: ["modules/实验/𠮷/"], },
    { id: "exact", depends_on: [], watches: ["modules/实验/𠮷"], },
  ])
  let paths = [
    "modules/实验/𠮷", "modules/实验/𠮷/file with space.mbt", "modules/实验/𠮷田/readme.md",
  ]
  let directories = graph.watches.prepare_directory_index(128)
  for path in paths {
    assert_true(
      graph.watches.match_path(path, directories) ==
      graph.watches.match_path(path, None),
    )
  }
  let plan = graph.plan(paths)
  assert_true(plan.unmatched == ["modules/实验/𠮷田/readme.md"])
  assert_true(
    plan.stages[0][0].reason
    is Direct("modules/实验/𠮷/file with space.mbt", "modules/实验/𠮷/"),
  )
  assert_true(
    plan.stages[0][1].reason
    is Direct("modules/实验/𠮷", "modules/实验/𠮷"),
  )
}

///|
test "small batches only match complete directory prefixes in precedence order" {
  let graph = Graph::new([
    {
      id: "build",
      depends_on: [],
      watches: [
        "src/ab𠮷/tool/", "src/ab/", "src/other/long-rule/", "src/", "src/ab𠮷/tool/main.mbt",
        "src/ab𠮷/",
      ],
    },
  ])
  let path = "src/ab𠮷/tool/main.mbt"
  let matches = graph.watches.match_path(path, None)
  assert_eq(matches.map(index => graph.watches.rules[index].watch), [
    path, "src/", "src/ab𠮷/", "src/ab𠮷/tool/",
  ])
  assert_eq(
    matches,
    graph.watches.match_path(path, graph.watches.prepare_directory_index(64)),
  )
}

///|
test "a missing directory prefix still rejects invalid later path components" {
  let graph = Graph::new([{ id: "a", depends_on: [], watches: ["src/"], }])
  let paths = Array::makei(64, index => "src/" + index.to_string())
  paths.push("unwatched/folder/../file")
  let rejected = try {
    ignore(graph.plan(paths))
    false
  } catch {
    Invalid(_) => true
    error => raise error
  }
  assert_true(rejected)
}

///|
test "duplicate paths preserve the original input and audit each path once" {
  let baseline = Graph::new([
    { id: "build", depends_on: [], watches: ["src/"], },
  ])
  let candidate = Graph::new([])
  let paths = Array::makei(96, index => {
    if index % 2 == 0 {
      "uncovered/file"
    } else {
      "src/very/deep/path/file"
    }
  })
  let original = paths.copy()
  let plan = baseline.plan(paths)
  assert_true(plan.unmatched == ["uncovered/file"])
  assert_true(
    plan.stages[0][0].reason is Direct("src/very/deep/path/file", "src/"),
  )
  let coverage = baseline.audit_with_coverage(candidate, paths)
  assert_eq(coverage.report.checked_paths, 2)
  assert_true(coverage.baseline_unmatched == ["uncovered/file"])
  assert_true(
    coverage.report.regressions
    is [
      PathUncovered("src/very/deep/path/file"),
      TaskOmitted(
        "src/very/deep/path/file",
        "build",
        Direct("src/very/deep/path/file", "src/"),
      ),
    ],
  )
  assert_true(paths == original)
}
