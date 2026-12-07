///|
test "stable layers wait for every dependency of a converging task" {
  let graph = Graph::new([
    { id: "z", depends_on: ["d", "c", "b"], watches: [], },
    { id: "c", depends_on: ["a"], watches: [], },
    { id: "b", depends_on: [], watches: [], },
    { id: "d", depends_on: ["a"], watches: [], },
    { id: "a", depends_on: [], watches: [], },
  ])
  assert_true(graph.layers == [[0, 1], [2, 3], [4]])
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
