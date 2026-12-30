"""Run the documented public API from an isolated MoonBit consumer."""
import argparse
import json
from pathlib import Path
import posixpath
import re
import subprocess
import tempfile
from urllib.parse import unquote, urlsplit
from zipfile import ZipFile


MODULE = "sssssurf/moon-impact-plan"
REGISTRY_VERSION = "0.4.1"
BUILD = Path(__file__).resolve().parents[1] / "_build"
EXAMPLE = '''fn main {
  let manifest =
    #|{"version":1,"tasks":[{"id":"build","depends_on":[],"watches":["src/"]}]}
  let empty =
    #|{"version":1,"tasks":[]}
  let graph = @impact.parse_manifest(manifest)
  let plan = graph.plan(["src/main.mbt"])
  println(plan.to_json().stringify())
  let report = graph.audit_with_coverage(@impact.parse_manifest(empty), ["src/main.mbt", "unknown"])
  println(report.to_json().stringify())
}
'''
EXPECTED = {
    "version": 1,
    "stages": [[{
        "task": "build",
        "reason": {"kind": "direct", "path": "src/main.mbt", "watch": "src/"},
    }]],
    "unmatched": [],
}
EXPECTED_AUDIT = {
    "version": 1,
    "checked_paths": 2,
    "baseline_unmatched": ["unknown"],
    "regressions": [
        {"kind": "path_uncovered", "path": "src/main.mbt"},
        {
            "kind": "task_omitted", "path": "src/main.mbt", "task": "build",
            "baseline_reason": {"kind": "direct", "path": "src/main.mbt", "watch": "src/"},
        },
    ],
}


def verify_package_links(archive):
    """Resolve inline Markdown file links against the ZIP, never the checkout."""
    files = {entry.filename for entry in archive.infolist() if not entry.is_dir()}
    checked = 0
    missing = []
    for name in sorted(files):
        if not name.endswith(".md"):
            continue
        markdown = archive.read(name).decode("utf-8")
        for link in re.findall(r"\]\(([^)\s]+)", markdown):
            url = urlsplit(link)
            if url.scheme or url.netloc or not url.path:
                continue
            target = posixpath.normpath(posixpath.join(posixpath.dirname(name), unquote(url.path)))
            if target not in files:
                missing.append(f"{name} -> {link}")
            checked += 1
    if missing:
        raise ValueError("Missing package link targets: " + ", ".join(missing))
    print(f"Verified {checked} local Markdown links in the package.")


def run(directory, *args):
    result = subprocess.run(
        ["moon", *args], cwd=directory, capture_output=True,
        encoding="utf-8", errors="replace", timeout=90,
    )
    if result.returncode != 0:
        raise RuntimeError(result.stderr + result.stdout)
    return result.stdout


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--archive", type=Path)
    source.add_argument("--registry", action="store_true")
    args = parser.parse_args()

    BUILD.mkdir(exist_ok=True)
    # Dependency build paths are nested when installing from the registry.
    with tempfile.TemporaryDirectory(prefix="consumer-", dir=BUILD) as temporary:
        directory = Path(temporary)
        consumer = directory / "consumer"
        consumer.mkdir()
        mod = consumer / "moon.mod"
        mod.write_text('name = "verification/consumer"\n', encoding="utf-8")
        (consumer / "moon.pkg").write_text(
            'import {\n  "' + MODULE + '" @impact,\n}\n\npkgtype(kind: "executable")\n',
            encoding="utf-8",
        )
        (consumer / "main.mbt").write_text(EXAMPLE, encoding="utf-8")
        if args.archive:
            with ZipFile(args.archive) as archive:
                required = {
                    "LICENSE", "README.md", "moon.mod", "moon.pkg", "pkg.generated.mbti",
                    "docs/acceptance.md", "docs/verification.md",
                }
                missing = required - set(archive.namelist())
                if missing:
                    raise ValueError(f"Missing package files: {sorted(missing)}")
                verify_package_links(archive)
                archive.extractall(directory / "library")
            (directory / "moon.work").write_text(
                'members = ["consumer", "library"]\n', encoding="utf-8",
            )
            mod.write_text(
                mod.read_text(encoding="utf-8") + f'\nimport {{\n  "{MODULE}@0.0.0",\n}}\n',
                encoding="utf-8",
            )
            # Resolve the actual archive version from the local workspace member.
            run(consumer, "work", "sync")
            source_name = f"archive {args.archive.name}"
        else:
            run(consumer, "add", f"{MODULE}@{REGISTRY_VERSION}")
            source_name = f"Mooncakes {MODULE}@{REGISTRY_VERSION}"

        output = run(consumer, "run", "--target", "js", "--frozen", "--deny-warn", ".")
        assert [json.loads(line) for line in output.splitlines()] == [EXPECTED, EXPECTED_AUDIT], output
    print(f"Fresh consumer verified the public API from {source_name}.")


if __name__ == "__main__":
    main()
