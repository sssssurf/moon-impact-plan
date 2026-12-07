///|
test "only actual downstream tasks expand the impact set" {
  let graph = Graph::new([
    { id: "shared", depends_on: ["base"], watches: [], },
    { id: "base", depends_on: [], watches: [], },
    { id: "api", depends_on: ["shared"], watches: ["api/"], },
    { id: "docs", depends_on: ["shared"], watches: ["docs/"], },
    { id: "deploy", depends_on: ["api"], watches: [], },
  ])
  let plan = graph.plan(["api/main.mbt"])
  assert_true(
    plan.stages.map(stage => stage.map(e => e.task)) ==
    [["base"], ["shared"], ["api"], ["deploy"]],
  )
  assert_true(plan.stages[0][0].reason is Prerequisite("shared"))
  assert_true(plan.stages[1][0].reason is Prerequisite("api"))
  assert_true(plan.stages[2][0].reason is Direct("api/main.mbt", "api/"))
  assert_true(plan.stages[3][0].reason is Downstream("api", "api/main.mbt"))
}

///|
test "multiple seeds prefer shortest impact witness and preserve direct hits" {
  let graph = Graph::new([
    { id: "a", depends_on: [], watches: ["a"], },
    { id: "b", depends_on: ["a"], watches: [], },
    { id: "c", depends_on: ["b", "z"], watches: [], },
    { id: "d", depends_on: ["c"], watches: ["d"], },
    { id: "z", depends_on: [], watches: ["z"], },
  ])
  let plan = graph.plan(["a", "z", "d"])
  assert_true(plan.stages[1][0].reason is Downstream("a", "a"))
  assert_true(plan.stages[2][0].reason is Downstream("z", "z"))
  assert_true(plan.stages[3][0].reason is Direct("d", "d"))
}

///|
test "empty or unmapped paths leave stages empty; invalid paths fail" {
  let graph = Graph::new([{ id: "a", depends_on: [], watches: ["src/"], }])
  assert_true(graph.plan([]).stages.is_empty())
  let plan = graph.plan(["readme.md"])
  assert_true(plan.stages.is_empty())
  assert_true(plan.unmatched == ["readme.md"])
  let rejected = try {
    ignore(graph.plan(["src/a", "../outside"]))
    false
  } catch {
    Invalid(_) => true
    error => raise error
  }
  assert_true(rejected)
}

///|
test "a long dependency chain is planned iteratively" {
  let tasks = Array::makei(1500, index => {
    let id = "t" + index.to_string()
    let depends_on = if index == 0 {
      []
    } else {
      ["t" + (index - 1).to_string()]
    }
    let watches = if index == 0 { ["changed"] } else { [] }
    { id, depends_on, watches, }
  })
  let plan = Graph::new(tasks).plan(["changed"])
  assert_true(plan.stages.length() == 1500)
  assert_true(plan.stages[1499][0].reason is Downstream("t1498", "changed"))
}
