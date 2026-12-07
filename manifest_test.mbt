///|
test "read a versioned manifest through the public entry point" {
  let text =
    #|{"version":1,"tasks":[{"id":"a","watches":["src/"],"depends_on":[]}]}
  let result = @moon-impact-plan.parse_manifest(text).plan(["src/中文"])
  assert_true(result.stages[0][0].task == "a")
}

///|
test "reject malformed or ambiguous manifests" {
  let inputs = [
    "{", "{\"version\":1,\"version\":1,\"tasks\":[]}", "{\"version\":2,\"tasks\":[]}",
    "{\"version\":\"1\",\"tasks\":[]}", "{\"version\":1,\"tasks\":[],\"task\":[]}",
    "{\"version\":1.0000000000000001,\"tasks\":[]}", "{\"version\":1,\"tasks\":[{}]}",
    "{\"version\":1,\"tasks\":[{\"id\":\"a\",\"watches\":[],\"depends_on\":[1]}]}",
    "{\"version\":1,\"tasks\":[{\"id\":\"a\",\"watches\":[],\"depend_on\":[]}]}",
  ]
  for input in inputs {
    let invalid = try {
      ignore(@moon-impact-plan.parse_manifest(input))
      false
    } catch {
      _ => true
    }
    assert_true(invalid)
  }
}
