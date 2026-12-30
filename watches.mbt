///|
priv struct PathHit {
  path : String
  watch : String
}

///|
priv struct WatchIndex {
  by_watch : Map[String, Int32]
  rules : Array[WatchRule]
  directory_lengths : Array[Int32]
}

///|
priv struct DirectoryIndex {
  edges : Map[(Int32, String), Int32]
  rules : Array[Int32?]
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
  let directory_lengths = []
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
          if watch.has_suffix("/") {
            directory_lengths.push(watch.length())
          }
        }
      }
    }
  }
  directory_lengths.sort()
  directory_lengths.dedup()
  { by_watch, rules, directory_lengths, }
}

///|
fn WatchIndex::prepare_directory_index(
  self : WatchIndex,
  path_count : Int32,
) -> DirectoryIndex? {
  // A small query can probe the manifest's existing lookup directly.
  guard path_count >= 64 && !self.directory_lengths.is_empty() else {
    return None
  }
  let edges : Map[(Int32, String), Int32] = Map([])
  let rules : Array[Int32?] = [None]
  for rule, entry in self.rules {
    if entry.watch.strip_suffix("/") is Some(directory) {
      let mut parent = 0
      for component in directory.split("/") {
        let edge = (parent, component.to_owned())
        parent = match edges.get(edge) {
          Some(child) => child
          None => {
            let child = rules.length()
            edges[edge] = child
            rules.push(None)
            child
          }
        }
      }
      rules[parent] = Some(rule)
    }
  }
  Some({ edges, rules, })
}

///|
fn WatchIndex::match_paths(
  self : WatchIndex,
  changed : Array[String],
) -> (Map[Int32, PathHit], Array[String]) raise PlanError {
  let ordered = sorted_distinct_paths(changed)
  let hits : Map[Int32, PathHit] = Map([])
  let directories = self.prepare_directory_index(ordered.length())
  let unmatched = []
  let expanded : Map[Int32, Unit] = Map([])
  for path in ordered {
    validate_changed_path(path)
    let matching = self.match_path(path, directories)
    if matching.is_empty() {
      unmatched.push(path)
      continue
    }
    if ordered.length() > 1 {
      // Sorted paths give a shared rule its first witness on its first hit.
      // Later hits still cover the path, but cannot select another task.
      matching.retain(rule => {
        let entry = self.rules[rule]
        if entry.tasks.length() == 1 || !entry.watch.has_suffix("/") {
          return true
        }
        if expanded.contains(rule) {
          return false
        }
        expanded[rule] = ()
        true
      })
    }
    self.record_matches(path, matching, hits)
  }
  (hits, unmatched)
}

///|
fn sorted_distinct_paths(paths : Array[String]) -> Array[String] {
  let ordered = paths.copy()
  ordered.sort_by(String::lexical_compare)
  ordered.dedup()
  ordered
}

///|
fn validate_changed_path(path : String) -> Unit raise PlanError {
  guard valid_path(path[:]) else {
    raise Invalid("invalid changed path " + Json(path).stringify())
  }
}

///|
// The caller validates the whole path even when no directory edge matches.
fn WatchIndex::match_path(
  self : WatchIndex,
  path : String,
  directories : DirectoryIndex?,
) -> Array[Int32] {
  let matched = []
  if self.by_watch.get(path) is Some(rule) {
    matched.push(rule)
  }
  match directories {
    None =>
      for length in self.directory_lengths {
        // A directory only matches a descendant, so leave a suffix in the path.
        if length >= path.length() {
          break
        }
        let prefix = path[:length]
        if prefix.has_suffix("/") &&
          self.by_watch.get(prefix.to_owned()) is Some(rule) {
          matched.push(rule)
        }
      }
    Some(index) => {
      let components = path.split("/")
      if components.next() is Some(first) {
        let mut parent = 0
        let mut component = first
        for following in components {
          guard index.edges.get((parent, component.to_owned())) is Some(child) else {
            break
          }
          if index.rules[child] is Some(rule) {
            matched.push(rule)
          }
          parent = child
          component = following
        }
      }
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

///|
fn WatchIndex::has_file_match(
  self : WatchIndex,
  matching : Array[Int32],
) -> Bool {
  guard matching is [first, ..] else { return false }
  // Exact-file rules always precede directory rules in a match sequence.
  !self.rules[first].watch.has_suffix("/")
}
