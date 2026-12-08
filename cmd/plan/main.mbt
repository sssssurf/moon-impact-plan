///|
extern "js" fn read_regular_file(path : String, limit : Int32) -> Bytes? =
  #| (path, limit) => {
  #|   const fs = require('node:fs');
  #|   try {
  #|     const fd = fs.openSync(path, fs.constants.O_RDONLY | (fs.constants.O_NONBLOCK || 0));
  #|     try {
  #|       const stat = fs.fstatSync(fd);
  #|       if (!stat.isFile() || stat.size > limit) return undefined;
  #|       const bytes = new Uint8Array(stat.size);
  #|       let offset = 0;
  #|       while (offset < bytes.length) {
  #|         const size = fs.readSync(fd, bytes, offset, bytes.length - offset, null);
  #|         if (size === 0) return undefined;
  #|         offset += size;
  #|       }
  #|       const after = fs.fstatSync(fd);
  #|       if (after.size !== stat.size || after.mtimeMs !== stat.mtimeMs ||
  #|           after.ctimeMs !== stat.ctimeMs) return undefined;
  #|       return bytes;
  #|     } finally {
  #|       fs.closeSync(fd);
  #|     }
  #|   } catch {
  #|     return undefined;
  #|   }
  #| }

///|
extern "js" fn set_exit_code(code : Int32) -> Unit =
  #| (code) => { process.exitCode = code; }

///|
extern "js" fn stderr(text : String) -> Unit =
  #| (text) => { console.error(text); }

///|
let usage : String =
  #|Usage: moon-impact-plan plan MANIFEST [--reject-unmatched] -- [PATH...]
  #|       moon-impact-plan plan MANIFEST [--reject-unmatched] --changed-z FILE
  #|       moon-impact-plan audit BASE CANDIDATE [--require-baseline-coverage] -- [PATH...]
  #|       moon-impact-plan audit BASE CANDIDATE [--require-baseline-coverage] --changed-z FILE
  #|
  #|Read explicit paths or a NUL-delimited UTF-8 file (git diff -z).
  #|Exit codes: 0 success, 2 invalid input, 3 unmatched paths in strict planning,
  #|            4 baseline coverage lost in audit, 5 incomplete baseline coverage in strict audit.

///|
fn load_text(
  path : String,
  strip_bom~ : Bool = false,
) -> String raise @impact.PlanError {
  let filename = Json(path).stringify()
  guard read_regular_file(path, 8 * 1024 * 1024) is Some(bytes) else {
    raise @impact.Invalid(
      "cannot read a stable regular file up to 8 MiB at " + filename,
    )
  }
  @utf8.decode(bytes[:], ignore_bom=strip_bom) catch {
    _ => raise @impact.Invalid("invalid UTF-8 in " + filename)
  }
}

///|
fn changed_paths(
  args : ArrayView[String],
) -> Array[String] raise @impact.PlanError {
  match args {
    ["--", .. paths] => paths.to_owned()
    ["--changed-z", file] => {
      let text = load_text(file)
      if text.is_empty() {
        return []
      }
      guard text.strip_suffix("\u{0}") is Some(entries) else {
        raise @impact.Invalid("changed path file must end with a NUL byte")
      }
      entries.split("\u{0}").map(path => path.to_owned()).to_array()
    }
    _ =>
      raise @impact.Invalid(
        "expected -- followed by paths, or --changed-z FILE; see --help",
      )
  }
}

///|
fn run(args : ArrayView[String]) -> Int32 raise @impact.PlanError {
  match args {
    ["--help"] => {
      println(usage)
      0
    }
    ["plan", manifest, .. options] => {
      let (strict, paths) = match options {
        ["--reject-unmatched", .. paths] => (true, paths)
        _ => (false, options)
      }
      let graph = @impact.parse_manifest(load_text(manifest, strip_bom=true))
      let result = graph.plan(changed_paths(paths))
      println(result.to_json().stringify())
      if strict && !result.unmatched.is_empty() {
        3
      } else {
        0
      }
    }
    ["audit", baseline, candidate, .. args] => {
      let before = @impact.parse_manifest(load_text(baseline, strip_bom=true))
      let after = @impact.parse_manifest(load_text(candidate, strip_bom=true))
      let (strict, paths) = match args {
        ["--require-baseline-coverage", .. paths] => (true, paths)
        _ => (false, args)
      }
      let audit = before.audit_with_coverage(after, changed_paths(paths))
      if strict {
        println(audit.to_json().stringify())
        if audit.report.checked_paths == 0 ||
          !audit.baseline_unmatched.is_empty() {
          return 5
        }
      } else {
        println(audit.report.to_json().stringify())
      }
      if audit.report.regressions.is_empty() {
        0
      } else {
        4
      }
    }
    _ =>
      raise @impact.Invalid(
        "expected plan MANIFEST or audit BASE CANDIDATE; see --help",
      )
  }
}

///|
fn main {
  let code = run(@env.args()[2:]) catch {
    error => {
      stderr(error.to_json().stringify())
      2
    }
  }
  set_exit_code(code)
}
