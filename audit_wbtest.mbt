///|
test "a second changed file cannot hide a coverage regression" {
  let before = Graph::new([
    { id: "api", depends_on: [], watches: ["old/", "new/"], },
    { id: "smoke", depends_on: ["api"], watches: [], },
  ])
  let after = Graph::new([
    { id: "api", depends_on: [], watches: ["new/"], },
    { id: "smoke", depends_on: ["api"], watches: [], },
  ])
  let report = before.audit(after, ["old/API.mbt", "new/API.mbt", "old/API.mbt"])
  assert_true(report.checked_paths == 2)
  assert_true(
    report.regressions
    is [
      PathUncovered("old/API.mbt"),
      TaskOmitted("old/API.mbt", "api", Direct("old/API.mbt", "old/")),
      TaskOmitted("old/API.mbt", "smoke", Downstream("api", "old/API.mbt")),
    ],
  )
}

///|
test "a task can remain in the plan as a prerequisite and still lose impact coverage" {
  let before = Graph::new([
    { id: "api", depends_on: [], watches: ["source"], },
    { id: "smoke", depends_on: ["api"], watches: ["source"], },
  ])
  let after = Graph::new([
    { id: "api", depends_on: [], watches: [], },
    { id: "smoke", depends_on: ["api"], watches: ["source"], },
  ])
  let report = before.audit(after, ["source"])
  assert_true(
    report.regressions
    is [
      TaskDowngraded(
        "source",
        "api",
        Direct("source", "source"),
        Prerequisite("smoke"),
      ),
    ],
  )
}

///|
test "audit orders omissions and transitive downgrades by baseline stage" {
  let before = Graph::new([
    { id: "prepare", depends_on: [], watches: ["src/"], },
    { id: "build", depends_on: ["prepare"], watches: [], },
    { id: "smoke", depends_on: ["build"], watches: [], },
    { id: "lint", depends_on: [], watches: ["src/"], },
  ])
  let after = Graph::new([
    { id: "prepare", depends_on: [], watches: [], },
    { id: "build", depends_on: ["prepare"], watches: [], },
    { id: "smoke", depends_on: ["build"], watches: ["src/"], },
  ])
  let report = before.audit(after, ["src/main"])
  assert_true(
    report.regressions
    is [
      TaskOmitted("src/main", "lint", Direct("src/main", "src/")),
      TaskDowngraded(
        "src/main",
        "prepare",
        Direct("src/main", "src/"),
        Prerequisite("build"),
      ),
      TaskDowngraded(
        "src/main",
        "build",
        Downstream("prepare", "src/main"),
        Prerequisite("smoke"),
      ),
    ],
  )
}

///|
test "broader coverage and changed execution-only prerequisites pass an audit" {
  let before = Graph::new([
    { id: "seed", depends_on: [], watches: [], },
    { id: "test", depends_on: ["seed"], watches: ["src/a"], },
  ])
  let after = Graph::new([{ id: "test", depends_on: [], watches: ["src/"], }])
  let report = before.audit(after, ["src/a", "src/b", "elsewhere"])
  assert_true(report.checked_paths == 3)
  assert_true(report.regressions.is_empty())
}

///|
test "an invalid path fails the audit even when the baseline is empty" {
  let empty = Graph::new([])
  let rejected = try {
    ignore(empty.audit(empty, ["a", "../invalid"]))
    false
  } catch {
    Invalid(_) => true
    error => raise error
  }
  assert_true(rejected)
}

///|
test "audit exposes paths the baseline cannot prove, even if the candidate covers them" {
  let before = Graph::new([{ id: "a", depends_on: [], watches: ["src/a"], }])
  let after = Graph::new([{ id: "a", depends_on: [], watches: ["src/b"], }])
  let result = before.audit_with_coverage(after, [
    "src/c", "src/b", "src/a", "src/b",
  ])
  assert_true(result.baseline_unmatched == ["src/b", "src/c"])
  assert_true(result.report.checked_paths == 3)
  assert_true(
    result.report.regressions
    is [PathUncovered("src/a"), TaskOmitted("src/a", "a", _)],
  )
}

///|
test "a shared audit pattern preserves each file and yields to exact rules" {
  let baseline = Graph::new([
    { id: "api", depends_on: [], watches: ["src/", "src/d"], },
    { id: "smoke", depends_on: ["api"], watches: [], },
  ])
  let candidate = Graph::new([
    { id: "api", depends_on: [], watches: ["src/c"], },
    { id: "smoke", depends_on: ["api"], watches: [], },
  ])
  let report = baseline.audit(candidate, [
    "src/b", "src/a", "src/c", "src/d", "src/e", "src/b",
  ])
  assert_true(report.checked_paths == 5)
  assert_true(report.regressions.length() == 12)
  let expected = [
    ("src/a", "src/"),
    ("src/b", "src/"),
    ("src/d", "src/d"),
    ("src/e", "src/"),
  ]
  for index, case in expected {
    let (file, expected_watch) = case
    let phase = index * 3
    assert_true(
      report.regressions[phase] is PathUncovered(path) && path == file,
    )
    assert_true(
      report.regressions[phase + 1]
      is TaskOmitted(path, "api", Direct(source, watch)) &&
      path == file &&
      source == file &&
      watch == expected_watch,
    )
    assert_true(
      report.regressions[phase + 2]
      is TaskOmitted(path, "smoke", Downstream("api", source)) &&
      path == file &&
      source == file,
    )
  }
}

///|
test "a shared downgrade keeps the candidate prerequisite witness" {
  let baseline = Graph::new([
    { id: "api", depends_on: [], watches: ["src/"], },
    { id: "smoke", depends_on: ["api"], watches: ["src/"], },
  ])
  let candidate = Graph::new([
    { id: "api", depends_on: [], watches: [], },
    { id: "smoke", depends_on: ["api"], watches: ["src/"], },
  ])
  let report = baseline.audit(candidate, ["src/a", "src/b"])
  assert_true(
    report.regressions
    is [
      TaskDowngraded(
        "src/a",
        "api",
        Direct("src/a", "src/"),
        Prerequisite("smoke"),
      ),
      TaskDowngraded(
        "src/b",
        "api",
        Direct("src/b", "src/"),
        Prerequisite("smoke"),
      ),
    ],
  )
}

///|
test "interleaved directory matches never reuse a different pattern across cache evictions" {
  let baseline = Graph::new([
    { id: "api", depends_on: [], watches: ["src/"], },
    { id: "smoke", depends_on: [], watches: ["src/"], },
  ])
  let unchanged = []
  let expected_omissions = []
  let paths = []
  for index in 0..<16 {
    let prefix = "src/" + index.to_string()
    let uncovered = prefix + "-a/file"
    let exception = prefix + "-b/"
    expected_omissions.push(uncovered)
    unchanged.push(exception)
    paths.push(uncovered)
    paths.push(exception + "file")
  }
  let candidate = Graph::new([
    { id: "api", depends_on: [], watches: ["src/"], },
    { id: "smoke", depends_on: [], watches: unchanged, },
  ])
  let report = baseline.audit(candidate, paths)
  expected_omissions.sort_by(String::lexical_compare)
  assert_true(report.checked_paths == 32)
  assert_true(report.regressions.length() == expected_omissions.length())
  for index, file in expected_omissions {
    assert_true(
      report.regressions[index]
      is TaskOmitted(path, "smoke", Direct(source, "src/")) &&
      path == file &&
      source == file,
    )
  }
}
