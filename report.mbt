///|
/// Convert a plan to the version-1 CI interchange format.
pub fn Plan::to_json(self : Plan) -> Json {
  let stages = self.stages.map(stage => {
    Json::array(
      stage.map(entry => {
        let reason : Json = match entry.reason {
          Direct(path, watch) =>
            { "kind": "direct", "path": path, "watch": watch }
          Downstream(via, path) =>
            { "kind": "downstream", "via": via, "path": path }
          Prerequisite(via) => { "kind": "prerequisite", "via": via }
        }
        { "task": entry.task, "reason": reason }
      }),
    )
  })
  {
    "version": 1,
    "stages": Json::array(stages),
    "unmatched": Json(self.unmatched),
  }
}

///|
/// Convert a validation failure into a structured diagnostic.
pub fn PlanError::to_json(self : PlanError) -> Json {
  match self {
    Invalid(message) =>
      { "version": 1, "error": "invalid_input", "message": message }
    Cycle(witness) => { "version": 1, "error": "cycle", "cycle": Json(witness) }
  }
}
