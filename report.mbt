///|
/// Convert a plan to the version-1 CI interchange format.
pub fn Plan::to_json(self : Plan) -> Json {
  let stages = self.stages.map(stage => {
    Json::array(
      stage.map(entry => {
        "task": entry.task,
        "reason": reason_json(entry.reason),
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
fn reason_json(reason : Reason) -> Json {
  match reason {
    Direct(path, watch) => { "kind": "direct", "path": path, "watch": watch }
    Downstream(via, path) => { "kind": "downstream", "via": via, "path": path }
    Prerequisite(via) => { "kind": "prerequisite", "via": via }
  }
}

///|
/// Convert path-level coverage changes to the version-1 audit format.
pub fn AuditReport::to_json(self : AuditReport) -> Json {
  let regressions : Array[Json] = self.regressions.map(regression => {
    match regression {
      PathUncovered(path) => { "kind": "path_uncovered", "path": path }
      TaskOmitted(path, task, reason) =>
        {
          "kind": "task_omitted",
          "path": path,
          "task": task,
          "baseline_reason": reason_json(reason),
        }
      TaskDowngraded(path, task, before, after) =>
        {
          "kind": "task_downgraded",
          "path": path,
          "task": task,
          "baseline_reason": reason_json(before),
          "candidate_reason": reason_json(after),
        }
    }
  })
  {
    "version": 1,
    "checked_paths": self.checked_paths,
    "regressions": Json::array(regressions),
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
