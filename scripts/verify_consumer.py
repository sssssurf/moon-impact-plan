"""Run the documented public API from an isolated MoonBit consumer."""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile
from zipfile import ZipFile


MODULE = "sssssurf/moon-impact-plan"
VERSION = "0.1.1"
EXAMPLE = '''fn main {
  let manifest =
    #|{"version":1,"tasks":[{"id":"build","depends_on":[],"watches":["src/"]}]}
  let plan = @impact.parse_manifest(manifest).plan(["src/main.mbt"])
  println(plan.to_json().stringify())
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


def run(directory, *args):
    result = subprocess.run(
        ["moon", *args], cwd=directory, capture_output=True,
        encoding="utf-8", timeout=90,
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

    with tempfile.TemporaryDirectory() as temporary:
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
                required = {"LICENSE", "README.md", "moon.mod", "moon.pkg", "pkg.generated.mbti"}
                assert required.issubset(archive.namelist()), required - set(archive.namelist())
                archive.extractall(directory / "library")
            (directory / "moon.work").write_text(
                'members = ["consumer", "library"]\n', encoding="utf-8",
            )
            mod.write_text(
                mod.read_text(encoding="utf-8") + f'\nimport {{\n  "{MODULE}@{VERSION}",\n}}\n',
                encoding="utf-8",
            )
        else:
            run(consumer, "add", f"{MODULE}@{VERSION}")

        output = run(consumer, "run", "--target", "js", "--deny-warn", ".")
        assert json.loads(output) == EXPECTED, output
    print(f"Fresh consumer verified {MODULE}@{VERSION} from " + (
        "the release archive." if args.archive else "Mooncakes."
    ))


if __name__ == "__main__":
    main()
