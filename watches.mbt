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
  task_count : Int32,
) -> (Array[PathHit?], Array[String]) raise PlanError {
  let ordered = changed.copy()
  ordered.sort_by(String::lexical_compare)
  let hits = Array::make(task_count, None)
  let unmatched = []
  let mut previous = None
  for path in ordered {
    if previous == Some(path) {
      continue
    }
    previous = Some(path)
    guard valid_path(path[:]) else {
      raise Invalid("invalid changed path " + Json(path).stringify())
    }
    let mut matched = self.record(path, path, hits)
    // A directory rule has a final slash. Only proper whole-component
    // prefixes can match, so "lib/" cannot select "library/file".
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
    if !matched {
      unmatched.push(path)
    }
  }
  (hits, unmatched)
}

///|
fn WatchIndex::record(
  self : WatchIndex,
  watch : String,
  path : String,
  hits : Array[PathHit?],
) -> Bool {
  guard self.rules.get(watch) is Some(tasks) else { return false }
  for index in tasks {
    if hits[index] is None {
      hits[index] = Some({ path, watch, })
    }
  }
  true
}
