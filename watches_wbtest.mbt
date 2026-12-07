///|
test "match exact files and whole directories once per changed path" {
  let graph = Graph::new([
    { id: "a", depends_on: [], watches: ["lib/", "lib/exact", "lib/"], },
    { id: "b", depends_on: [], watches: ["lib/tools/"], },
  ])
  let (hits, unmatched) = WatchIndex::new(graph.nodes).match_paths(
    ["library/x", "lib/tools/中文", "lib/exact", "library/x", "lib"],
    graph.nodes.length(),
  )
  assert_true(hits[0] is Some({ path: "lib/exact", watch: "lib/exact", }))
  assert_true(
    hits[1] is Some({ path: "lib/tools/中文", watch: "lib/tools/", }),
  )
  assert_true(unmatched == ["lib", "library/x"])
}

///|
test "unmatched is reported per path even after a task is selected" {
  let graph = Graph::new([{ id: "a", depends_on: [], watches: ["src/"], }])
  let (_, unmatched) = WatchIndex::new(graph.nodes).match_paths(
    ["src/a", "src/b", "docs/a"],
    1,
  )
  assert_true(unmatched == ["docs/a"])
}
