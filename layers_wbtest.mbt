///|
test "stable layers wait for every dependency of a converging task" {
  let graph = Graph::new([
    { id: "z", depends_on: ["d", "c", "b"], watches: [], },
    { id: "c", depends_on: ["a"], watches: [], },
    { id: "b", depends_on: [], watches: [], },
    { id: "d", depends_on: ["a"], watches: [], },
    { id: "a", depends_on: [], watches: [], },
  ])
  assert_true(graph.ranks == [0, 0, 1, 1, 2])
}

///|
test "sparse planning keeps the longest prerequisite chain and task ID order" {
  let graph = Graph::new([
    { id: "z-long", depends_on: ["y-root"], watches: [], },
    { id: "y-root", depends_on: [], watches: [], },
    { id: "b-root", depends_on: [], watches: [], },
    { id: "a-build", depends_on: ["b-root", "z-long"], watches: ["src/"], },
    { id: "c-test", depends_on: ["a-build"], watches: [], },
    { id: "d-test", depends_on: ["a-build"], watches: [], },
    { id: "unrelated", depends_on: [], watches: ["docs/"], },
  ])
  let plan = graph.plan(["src/a.mbt"])
  assert_true(
    plan.stages.map(stage => stage.map(entry => entry.task)) ==
    [["b-root", "y-root"], ["z-long"], ["a-build"], ["c-test", "d-test"]],
  )
  assert_true(plan.stages[0][0].reason is Prerequisite("a-build"))
  assert_true(plan.stages[3][1].reason is Downstream("a-build", "src/a.mbt"))
}

///|
test "dense and sparse plans use the same stage ordering" {
  let selected : Array[Task] = [
    { id: "b-root", depends_on: [], watches: [], },
    { id: "a-root", depends_on: [], watches: [], },
    { id: "compile", depends_on: ["b-root", "a-root"], watches: ["src/"], },
    { id: "z-test", depends_on: ["compile"], watches: [], },
    { id: "a-test", depends_on: ["compile"], watches: [], },
  ]
  let dense = Graph::new(selected)
  let mostly_unrelated = selected.copy()
  for number in 0..<36 {
    mostly_unrelated.push({
      id: "unrelated-" + number.to_string(),
      depends_on: [],
      watches: ["docs/"],
    })
  }
  let sparse = Graph::new(mostly_unrelated)
  assert_true(
    dense.plan(["src/a"]).to_json() == sparse.plan(["src/a"]).to_json(),
  )
}

///|
test "cycle report omits an acyclic path leading into the cycle" {
  let cycle = try {
    ignore(
      Graph::new([
        { id: "consumer", depends_on: ["y"], watches: [], },
        { id: "z", depends_on: ["y"], watches: [], },
        { id: "y", depends_on: ["z", "ready"], watches: [], },
        { id: "ready", depends_on: [], watches: [], },
      ]),
    )
    []
  } catch {
    Cycle(witness) => witness
    error => raise error
  }
  assert_true(cycle == ["y", "z", "y"])
}

///|
test "self dependency has a one-edge cycle" {
  let cycle = try {
    ignore(Graph::new([{ id: "a", depends_on: ["a"], watches: [], }]))
    []
  } catch {
    Cycle(witness) => witness
    error => raise error
  }
  assert_true(cycle == ["a", "a"])
}
