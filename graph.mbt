///|
pub(all) struct Task {
  id : String
  depends_on : Array[String]
  watches : Array[String]
}

///|
pub(all) suberror PlanError {
  Invalid(String)
  Cycle(Array[String])
}

///|
struct Node {
  id : String
  dependencies : Array[Int32]
  dependents : Array[Int32]
}

///|
pub struct Graph {
  priv nodes : Array[Node]
  priv ranks : Array[Int32]
  priv layers : Array[Array[Int32]]
  priv positions : Map[String, Int32]
  priv watches : WatchIndex
}

///|
fn valid_id(id : String) -> Bool {
  !id.is_empty() &&
  id
  .iter()
  .all(c => {
    match c {
      'a'..<='z' | 'A'..<='Z' | '0'..<='9' | '-' | '_' | '.' => true
      _ => false
    }
  })
}

///|
fn valid_path(path : StringView) -> Bool {
  !path.contains_any(chars="\\:\u{0}") &&
  path.split("/").all(part => part != "" && part != "." && part != "..")
}

///|
fn validate_watch(watch : String) -> Unit raise PlanError {
  let path = watch.strip_suffix("/").unwrap_or(watch[:])
  guard valid_path(path) else {
    raise Invalid("invalid watch path " + Json(watch).stringify())
  }
}

///|
pub fn Graph::new(tasks : Array[Task]) -> Graph raise PlanError {
  let ordered = tasks.copy()
  ordered.sort_by((left, right) => left.id.lexical_compare(right.id))
  let positions : Map[String, Int32] = Map([])
  let nodes : Array[Node] = []
  for index, task in ordered {
    guard valid_id(task.id) else {
      raise Invalid("invalid task id " + Json(task.id).stringify())
    }
    guard !positions.contains(task.id) else {
      raise Invalid("duplicate task " + task.id)
    }
    let watches = task.watches.copy()
    watches.sort_by(String::lexical_compare)
    for watch in watches {
      validate_watch(watch)
    }
    positions[task.id] = index
    nodes.push({ id: task.id, dependencies: [], dependents: [], })
  }
  for index, task in ordered {
    let dependencies = task.depends_on.copy()
    dependencies.sort_by(String::lexical_compare)
    let mut previous = None
    for dependency in dependencies {
      guard previous != Some(dependency) else {
        raise Invalid("duplicate dependency \{dependency} in \{task.id}")
      }
      guard positions.get(dependency) is Some(parent) else {
        raise Invalid("unknown dependency \{dependency} in \{task.id}")
      }
      nodes[index].dependencies.push(parent)
      nodes[parent].dependents.push(index)
      previous = Some(dependency)
    }
  }
  let ranks = build_ranks(nodes)
  let layers : Array[Array[Int32]] = []
  for index, rank in ranks {
    while layers.length() <= rank {
      layers.push([])
    }
    layers[rank].push(index)
  }
  { nodes, ranks, layers, positions, watches: WatchIndex::new(ordered), }
}

///|
fn Graph::compare_stage_order(
  self : Graph,
  left : Int32,
  right : Int32,
) -> Int32 {
  let order = self.ranks[left].compare(self.ranks[right])
  if order == 0 {
    left.compare(right)
  } else {
    order
  }
}
