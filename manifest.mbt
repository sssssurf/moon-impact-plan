///|
/// Read a strict version-1 task manifest and build its validated graph.
pub fn parse_manifest(text : String) -> Graph raise PlanError {
  let root = @json.parse(
    text[:],
    reject_duplicate_keys=true,
    preserve_number_repr=true,
  ) catch {
    error => raise Invalid("invalid manifest JSON: " + error.to_string())
  }
  let object = manifest_object(root, "manifest", ["version", "tasks"])
  guard object.get("version") is Some(Number(_, repr=Some("1"))) else {
    raise Invalid("manifest.version must be 1")
  }
  guard object.get("tasks") is Some(Array(tasks)) else {
    raise Invalid("manifest.tasks must be an array")
  }
  let decoded = []
  for index, task in tasks {
    let location = "tasks[\{index}]"
    let fields = manifest_object(task, location, ["id", "depends_on", "watches"])
    guard fields.get("id") is Some(String(id)) else {
      raise Invalid(location + ".id must be a string")
    }
    let depends_on = manifest_strings(
      fields.get("depends_on"),
      location + ".depends_on",
    )
    let watches = manifest_strings(fields.get("watches"), location + ".watches")
    decoded.push({ id, depends_on, watches, })
  }
  Graph::new(decoded)
}

///|
fn manifest_object(
  value : Json,
  location : String,
  allowed : Array[String],
) -> Map[String, Json] raise PlanError {
  guard value is Object(fields) else {
    raise Invalid(location + " must be an object")
  }
  for key, _ in fields {
    guard allowed.contains(key) else {
      raise Invalid(
        "unknown field " + Json(key).stringify() + " in " + location,
      )
    }
  }
  fields
}

///|
fn manifest_strings(
  value : Json?,
  location : String,
) -> Array[String] raise PlanError {
  guard value is Some(Array(items)) else {
    raise Invalid(location + " must be an array of strings")
  }
  items.map(item => {
    guard item is String(text) else {
      raise Invalid(location + " must contain only strings")
    }
    text
  })
}
