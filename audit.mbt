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
priv struct AuditPattern {
  baseline_rules : Array[Int32]
  candidate_rules : Array[Int32]
  regressions : Array[Regression]
}

///|
let retained_audit_patterns : Int32 = 8

///|
fn recent_pattern(
  patterns : Array[AuditPattern],
  baseline_rules : Array[Int32],
  candidate_rules : Array[Int32],
) -> Int32? {
  for index = patterns.length() - 1; index >= 0; index = index - 1 {
    let pattern = patterns[index]
    if pattern.baseline_rules == baseline_rules &&
      pattern.candidate_rules == candidate_rules {
      return Some(index)
    }
  }
  None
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
  let ordered = sorted_distinct_paths(paths)
  let baseline_directories = self.watches.prepare_directory_index(
    ordered.length(),
  )
  let candidate_directories = candidate.watches.prepare_directory_index(
    ordered.length(),
  )
  let regressions = []
  let baseline_unmatched = []
  let patterns : Array[AuditPattern] = []
  for path in ordered {
    validate_changed_path(path)
    let baseline_rules = self.watches.match_path(path, baseline_directories)
    if baseline_rules.is_empty() {
      baseline_unmatched.push(path)
      continue
    }
    let candidate_rules = candidate.watches.match_path(
      path, candidate_directories,
    )
    // An exact file watch can occur for only one of the deduplicated paths.
    let reusable = !self.watches.has_file_match(baseline_rules) &&
      !candidate.watches.has_file_match(candidate_rules)
    let recent = if reusable {
      recent_pattern(patterns, baseline_rules, candidate_rules)
    } else {
      None
    }
    if recent is Some(index) {
      let pattern = patterns[index]
      if index != patterns.length() - 1 {
        ignore(patterns.remove(index))
        patterns.push(pattern)
      }
      for regression in pattern.regressions {
        regressions.push(regression.at_path(path))
      }
    } else {
      let findings = self.audit_path(
        candidate, path, baseline_rules, candidate_rules,
      )
      for regression in findings {
        regressions.push(regression)
      }
      if reusable {
        // Reuse rules across interleaved paths without retaining a corpus-sized cache.
        if patterns.length() == retained_audit_patterns {
          ignore(patterns.remove(0))
        }
        patterns.push({
          baseline_rules,
          candidate_rules,
          regressions: findings,
        })
      }
    }
  }
  {
    report: { checked_paths: ordered.length(), regressions, },
    baseline_unmatched,
  }
}

///|
fn Graph::audit_path(
  self : Graph,
  candidate : Graph,
  path : String,
  baseline_rules : Array[Int32],
  candidate_rules : Array[Int32],
) -> Array[Regression] {
  let before_hits : Map[Int32, PathHit] = Map([])
  let after_hits : Map[Int32, PathHit] = Map([])
  self.watches.record_matches(path, baseline_rules, before_hits)
  candidate.watches.record_matches(path, candidate_rules, after_hits)
  let findings = []
  if candidate_rules.is_empty() {
    findings.push(PathUncovered(path))
  }
  let (before, _) = self.select_affected(before_hits)
  let (after, pending) = candidate.select_affected(after_hits)
  let lost : Array[(Int32, Int32?)] = []
  let mut may_be_prerequisite = false
  for index in before.keys() {
    let candidate_index = candidate.positions.get(self.nodes[index].id)
    if candidate_index is Some(other) {
      if after.contains(other) {
        continue
      }
      may_be_prerequisite = true
    }
    lost.push((index, candidate_index))
  }
  // Only a task that still exists can be downgraded to a prerequisite.
  if may_be_prerequisite {
    candidate.include_prerequisites(after, pending)
  }
  lost.sort_by((left, right) => self.compare_stage_order(left.0, right.0))
  for pair in lost {
    let (index, candidate_index) = pair
    let task = self.nodes[index].id
    let baseline_reason = before[index]
    let candidate_reason = match candidate_index {
      Some(other) => after.get(other)
      None => None
    }
    match candidate_reason {
      None => findings.push(TaskOmitted(path, task, baseline_reason))
      Some(Prerequisite(_) as reason) =>
        findings.push(TaskDowngraded(path, task, baseline_reason, reason))
      Some(_) => ()
    }
  }
  findings
}

///|
fn Regression::at_path(self : Regression, path : String) -> Regression {
  match self {
    PathUncovered(_) => PathUncovered(path)
    TaskOmitted(_, task, before) =>
      TaskOmitted(path, task, before.at_path(path))
    TaskDowngraded(_, task, before, after) =>
      TaskDowngraded(path, task, before.at_path(path), after)
  }
}

///|
fn Reason::at_path(self : Reason, path : String) -> Reason {
  match self {
    Direct(_, watch) => Direct(path, watch)
    Downstream(via, _) => Downstream(via, path)
    Prerequisite(_) => self
  }
}
