///|
pub(all) enum Regression {
  PathUncovered(String)
  TaskOmitted(String, String, Reason)
  TaskDowngraded(String, String, Reason, Reason)
}

///|
pub(all) struct AuditReport {
  checked_paths : Int32
  regressions : Array[Regression]
}

///|
pub(all) struct AuditCoverage {
  report : AuditReport
  baseline_unmatched : Array[String]
}

///|
/// Compare CI rules one path at a time so that a second changed file cannot
/// hide a task that the candidate rules would miss on its own.
pub fn Graph::audit(
  self : Graph,
  candidate : Graph,
  paths : Array[String],
) -> AuditReport raise PlanError {
  self.audit_with_coverage(candidate, paths).report
}

///|
/// Audit and identify paths for which the baseline provides no coverage.
pub fn Graph::audit_with_coverage(
  self : Graph,
  candidate : Graph,
  paths : Array[String],
) -> AuditCoverage raise PlanError {
  let ordered = paths.copy()
  ordered.sort_by(String::lexical_compare)
  let regressions = []
  let baseline_unmatched = []
  let mut previous = None
  let mut checked_paths = 0
  for path in ordered {
    if previous == Some(path) {
      continue
    }
    previous = Some(path)
    let before = self.plan([path])
    checked_paths += 1
    if !before.unmatched.is_empty() {
      baseline_unmatched.push(path)
      continue
    }
    let after = candidate.plan([path])
    if !after.unmatched.is_empty() {
      regressions.push(PathUncovered(path))
    }

    let candidate_reasons : Map[String, Reason] = Map([])
    for stage in after.stages {
      for entry in stage {
        candidate_reasons[entry.task] = entry.reason
      }
    }
    for stage in before.stages {
      for entry in stage {
        if entry.reason is Prerequisite(_) {
          continue
        }
        match candidate_reasons.get(entry.task) {
          None => regressions.push(TaskOmitted(path, entry.task, entry.reason))
          Some(Prerequisite(_) as reason) =>
            regressions.push(
              TaskDowngraded(path, entry.task, entry.reason, reason),
            )
          Some(_) => ()
        }
      }
    }
  }
  { report: { checked_paths, regressions, }, baseline_unmatched, }
}
