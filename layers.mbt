///|
fn build_ranks(nodes : Array[Node]) -> Array[Int32] raise PlanError {
  let remaining = nodes.map(node => node.dependencies.length())
  let ranks = Array::make(nodes.length(), 0)
  let ready : Array[Int32] = []
  for index, count in remaining {
    if count == 0 {
      ready.push(index)
    }
  }
  // A task's earliest stage is one beyond its latest dependency.
  for cursor = 0; cursor < ready.length(); cursor = cursor + 1 {
    let index = ready[cursor]
    let next_rank = ranks[index] + 1
    for dependent in nodes[index].dependents {
      if next_rank > ranks[dependent] {
        ranks[dependent] = next_rank
      }
      remaining[dependent] -= 1
      if remaining[dependent] == 0 {
        ready.push(dependent)
      }
    }
  }
  guard ready.length() == nodes.length() else {
    raise Cycle(find_cycle(nodes, remaining))
  }
  ranks
}

///|
// Every residual node depends on a residual node. Following only those
// edges eventually revisits a node. The repeated suffix is a concrete cycle.
fn find_cycle(nodes : Array[Node], remaining : Array[Int32]) -> Array[String] {
  let mut index = 0
  while remaining[index] == 0 {
    index += 1
  }
  let seen : Map[Int32, Int32] = Map([])
  let walk = []
  while seen.get(index) is None {
    seen[index] = walk.length()
    walk.push(nodes[index].id)
    index = nodes[index].dependencies
      .iter()
      .find_first(parent => remaining[parent] > 0)
      .unwrap()
  }
  let cycle = walk[seen[index]:].to_owned()
  cycle.push(nodes[index].id)
  cycle
}
