///|
test "graph nodes and edges have a stable order" {
  let graph = Graph::new([
    { id: "z", depends_on: ["b", "a"], watches: [], },
    { id: "b", depends_on: [], watches: [], },
    { id: "a", depends_on: [], watches: ["src/", "readme.md"], },
  ])
  assert_true(graph.nodes.map(node => node.id) == ["a", "b", "z"])
  assert_true(graph.nodes[2].dependencies == [0, 1])
  assert_true(graph.nodes[0].dependents == [2])
}

///|
test "graph rejects invalid task declarations" {
  let task : Task = { id: "app", depends_on: [], watches: [], }
  let expect_invalid = (tasks, message) => {
    try {
      ignore(Graph::new(tasks))
      fail("expected invalid graph")
    } catch {
      Invalid(actual) => assert_true(actual == message)
      error => raise error
    }
  }
  expect_invalid([task, task], "duplicate task app")
  expect_invalid(
    [{ ..task, depends_on: ["missing"], }],
    "unknown dependency missing in app",
  )
  expect_invalid(
    [{ ..task, depends_on: ["lib", "lib"], }, { ..task, id: "lib", }],
    "duplicate dependency lib in app",
  )
  expect_invalid(
    [{ ..task, id: "two words", }],
    "invalid task id \"two words\"",
  )
}

///|
test "watch paths accept Git-style paths and reject ambiguous spelling" {
  for path in ["docs/用法.md", "dir/a b", "src/", "README.md"] {
    validate_watch(path)
  }
  for path in ["", "/", "/src", "a//b", "a/../b", "./a", "C:/a", "a\\b"] {
    let invalid = try {
      validate_watch(path)
      false
    } catch {
      Invalid(_) => true
      error => raise error
    }
    assert_true(invalid)
  }
}
