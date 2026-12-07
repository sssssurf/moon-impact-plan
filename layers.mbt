///|
fn build_layers(nodes : Array[Node]) -> Array[Array[Int32]] raise PlanError {
  let remaining = nodes.map(node => node.dependencies.length())
  let mut ready : Array[Int32] = []
  for index, count in remaining {
    if count == 0 {
      ready.push(index)
    }
  }
  let layers = []
  let mut scheduled = 0
  while !ready.is_empty() {
    layers.push(ready)
    scheduled += ready.length()
    let next = []
    for index in ready {
      for dependent in nodes[index].dependents {
        remaining[dependent] -= 1
        if remaining[dependent] == 0 {
          next.push(dependent)
        }
      }
    }
    next.sort()
    ready = next
  }
  guard scheduled == nodes.length() else {
    raise Cycle(find_cycle(nodes, remaining))
  }
  layers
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
