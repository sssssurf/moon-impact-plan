///|
test "report has a versioned CI contract with every reason kind" {
  let text =
    #|{"version":1,"tasks":[
    #|{"id":"build","depends_on":["setup"],"watches":["src/"]},
    #|{"id":"setup","depends_on":[],"watches":[]},
    #|{"id":"test","depends_on":["build"],"watches":[]}]}
  let report = @moon-impact-plan.parse_manifest(text)
    .plan(["src/a", "README.md"])
    .to_json()
  let expected : Json = {
    "version": 1,
    "stages": [
      [
        {
          "task": "setup",
          "reason": { "kind": "prerequisite", "via": "build" },
        },
      ],
      [
        {
          "task": "build",
          "reason": { "kind": "direct", "path": "src/a", "watch": "src/" },
        },
      ],
      [
        {
          "task": "test",
          "reason": { "kind": "downstream", "via": "build", "path": "src/a" },
        },
      ],
    ],
    "unmatched": ["README.md"],
  }
  assert_true(report == expected)
}
