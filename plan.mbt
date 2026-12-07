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
  let (hits, unmatched) = self.watches.match_paths(changed, self.nodes.length())
  let reasons : Array[Reason?] = Array::make(self.nodes.length(), None)
  let queue : Array[Int32] = []
  let roots = []
  for index, hit in hits {
    if hit is Some({ path, watch, }) {
      reasons[index] = Some(Direct(path, watch))
      queue.push(index)
      roots.push(path)
    }
  }

  // All direct hits enter the queue before traversal. A direct reason wins
  // over a downstream reason even when another path affects a dependency.
  for cursor = 0; cursor < queue.length(); cursor = cursor + 1 {
    let index = queue[cursor]
    let node = self.nodes[index]
    let root_path = roots[cursor]
    for dependent in node.dependents {
      if reasons[dependent] is None {
        reasons[dependent] = Some(Downstream(node.id, root_path))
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
      if reasons[dependency] is None {
        reasons[dependency] = Some(Prerequisite(node.id))
        queue.push(dependency)
      }
    }
  }

  let stages = []
  for layer in self.layers {
    let entries = layer.filter_map(index => {
      reasons[index].map(reason => { task: self.nodes[index].id, reason, })
    })
    if !entries.is_empty() {
      stages.push(entries)
    }
  }
  { stages, unmatched, }
}
