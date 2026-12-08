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
    let before_hits : Map[Int32, PathHit] = Map([])
    checked_paths += 1
    if !self.watches.match_path(path, before_hits) {
      baseline_unmatched.push(path)
      continue
    }
    let after_hits : Map[Int32, PathHit] = Map([])
    if !candidate.watches.match_path(path, after_hits) {
      regressions.push(PathUncovered(path))
    }

    let before = self.select(before_hits)
    let after = candidate.select(after_hits)
    let affected = before
      .keys()
      .filter(index => !(before[index] is Prerequisite(_)))
      .to_array()
    // Match the ordering of the baseline plan without building its empty layers.
    affected.sort_by((left, right) => {
      let order = self.ranks[left].compare(self.ranks[right])
      if order == 0 {
        left.compare(right)
      } else {
        order
      }
    })
    for index in affected {
      let task = self.nodes[index].id
      let baseline_reason = before[index]
      let candidate_reason = match candidate.positions.get(task) {
        Some(candidate_index) => after.get(candidate_index)
        None => None
      }
      match candidate_reason {
        None => regressions.push(TaskOmitted(path, task, baseline_reason))
        Some(Prerequisite(_) as reason) =>
          regressions.push(TaskDowngraded(path, task, baseline_reason, reason))
        Some(_) => ()
      }
    }
  }
  { report: { checked_paths, regressions, }, baseline_unmatched, }
}
