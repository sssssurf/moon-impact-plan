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
