///|
priv struct PathHit {
  path : String
  watch : String
}

///|
priv struct WatchIndex {
  rules : Map[String, Array[Int32]]
}

///|
fn WatchIndex::new(tasks : Array[Task]) -> WatchIndex {
  let rules : Map[String, Array[Int32]] = Map([])
  for index, task in tasks {
    for watch in task.watches {
      match rules.get(watch) {
        Some(ids) => if ids.last() != Some(index) { ids.push(index) }
        None => rules[watch] = [index]
      }
    }
  }
  { rules, }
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
    if !self.match_path(path, hits) {
      unmatched.push(path)
    }
  }
  (hits, unmatched)
}

///|
fn WatchIndex::match_path(
  self : WatchIndex,
  path : String,
  hits : Map[Int32, PathHit],
) -> Bool raise PlanError {
  guard valid_path(path[:]) else {
    raise Invalid("invalid changed path " + Json(path).stringify())
  }
  let mut matched = self.record(path, path, hits)
  // Only whole-component prefixes can match a directory rule.
  let components = path.split("/")
  if components.next() is Some(first) {
    let mut directory = first.to_owned()
    for component in components {
      directory = directory + "/"
      if self.record(directory, path, hits) {
        matched = true
      }
      directory = directory + component.to_owned()
    }
  }
  matched
}

///|
fn WatchIndex::record(
  self : WatchIndex,
  watch : String,
  path : String,
  hits : Map[Int32, PathHit],
) -> Bool {
  guard self.rules.get(watch) is Some(tasks) else { return false }
  for index in tasks {
    if !hits.contains(index) {
      hits[index] = { path, watch, }
    }
  }
  true
}
