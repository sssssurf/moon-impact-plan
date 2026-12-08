///|
priv struct PathHit {
  path : String
  watch : String
}

///|
priv struct WatchIndex {
  by_watch : Map[String, Int32]
  rules : Array[WatchRule]
}

///|
priv struct WatchRule {
  watch : String
  tasks : Array[Int32]
}

///|
fn WatchIndex::new(tasks : Array[Task]) -> WatchIndex {
  let by_watch : Map[String, Int32] = Map([])
  let rules : Array[WatchRule] = []
  for index, task in tasks {
    for watch in task.watches {
      match by_watch.get(watch) {
        Some(rule) => {
          let tasks = rules[rule].tasks
          if tasks.last() != Some(index) {
            tasks.push(index)
          }
        }
        None => {
          by_watch[watch] = rules.length()
          rules.push({ watch, tasks: [index], })
        }
      }
    }
  }
  { by_watch, rules, }
}

///|
fn WatchIndex::match_paths(
  self : WatchIndex,
  changed : Array[String],
) -> (Map[Int32, PathHit], Array[String]) raise PlanError {
  let ordered = changed.copy()
  ordered.sort_by(String::lexical_compare)
  let hits : Map[Int32, PathHit] = Map([])
  let unmatched = []
  let mut previous = None
  for path in ordered {
    if previous == Some(path) {
      continue
    }
    previous = Some(path)
    let matching = self.match_path(path)
    if matching.is_empty() {
      unmatched.push(path)
    }
    self.record_matches(path, matching, hits)
  }
  (hits, unmatched)
}

///|
fn WatchIndex::match_path(
  self : WatchIndex,
  path : String,
) -> Array[Int32] raise PlanError {
  guard valid_path(path[:]) else {
    raise Invalid("invalid changed path " + Json(path).stringify())
  }
  let matched = []
  if self.by_watch.get(path) is Some(rule) {
    matched.push(rule)
  }
  // Only whole-component prefixes can match a directory rule.
  let components = path.split("/")
  if components.next() is Some(first) {
    let mut directory = first.to_owned()
    for component in components {
      directory = directory + "/"
      if self.by_watch.get(directory) is Some(rule) {
        matched.push(rule)
      }
      directory = directory + component.to_owned()
    }
  }
  matched
}

///|
fn WatchIndex::record_matches(
  self : WatchIndex,
  path : String,
  matching : Array[Int32],
  hits : Map[Int32, PathHit],
) -> Unit {
  for rule in matching {
    let { watch, tasks, } = self.rules[rule]
    for index in tasks {
      if !hits.contains(index) {
        hits[index] = { path, watch, }
      }
    }
  }
}
