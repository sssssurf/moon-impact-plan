///|
pub(all) enum Reason {
  Direct(String, String)
  Downstream(String, String)
  Prerequisite(String)
}

///|
pub(all) struct Entry {
  task : String
  reason : Reason
}

///|
pub(all) struct Plan {
  stages : Array[Array[Entry]]
  unmatched : Array[String]
}

///|
/// Explain which tasks are affected by the paths, then include the
/// prerequisites needed to run those tasks from a clean workspace.
pub fn Graph::plan(
  self : Graph,
  changed : Array[String],
) -> Plan raise PlanError {
  let (hits, unmatched) = self.watches.match_paths(changed)
  let reasons = self.select(hits)
  let selected = reasons.keys().to_array()
  selected.sort_by((left, right) => self.compare_stage_order(left, right))
  let stages = []
  let mut stage : Array[Entry] = []
  let mut previous_rank = -1
  for index in selected {
    let rank = self.ranks[index]
    if rank != previous_rank {
      stage = []
      stages.push(stage)
      previous_rank = rank
    }
    stage.push({ task: self.nodes[index].id, reason: reasons[index], })
  }
  { stages, unmatched, }
}

///|
fn Graph::select(
  self : Graph,
  hits : Map[Int32, PathHit],
) -> Map[Int32, Reason] {
  let reasons : Map[Int32, Reason] = Map([])
  let queue = hits.keys().to_array()
  queue.sort()
  let roots = []
  for index in queue {
    let { path, watch, } = hits[index]
    reasons[index] = Direct(path, watch)
    roots.push(path)
  }

  // All direct hits enter the queue before traversal. A direct reason wins
  // over a downstream reason even when another path affects a dependency.
  for cursor = 0; cursor < queue.length(); cursor = cursor + 1 {
    let index = queue[cursor]
    let node = self.nodes[index]
    let root_path = roots[cursor]
    for dependent in node.dependents {
      if !reasons.contains(dependent) {
        reasons[dependent] = Downstream(node.id, root_path)
        queue.push(dependent)
        roots.push(root_path)
      }
    }
  }

  // Walk prerequisites only after downstream propagation. Otherwise a
  // shared but unchanged dependency could select unrelated downstream tasks.
  for cursor = 0; cursor < queue.length(); cursor = cursor + 1 {
    let index = queue[cursor]
    let node = self.nodes[index]
    for dependency in node.dependencies {
      if !reasons.contains(dependency) {
        reasons[dependency] = Prerequisite(node.id)
        queue.push(dependency)
      }
    }
  }

  reasons
}
