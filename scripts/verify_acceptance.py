"""Verify a full Git checkout or an explicitly selected source archive."""
import argparse
from difflib import unified_diff
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory


ROOT = Path(__file__).resolve().parents[1]
TARGETS = ("js", "native", "wasm", "wasm-gc")


def run(*args, cwd=ROOT):
    print("+", *args, flush=True)
    subprocess.run(args, cwd=cwd, check=True)


def interface_text(path):
    text = path.read_text(encoding="utf-8")
    # rc1 and rc3 differ only in the generator's first-line comment.
    old_header = "// Generated using `moon info`, DON'T EDIT IT\n"
    if text.startswith(old_header):
        return "// Generated file, DON'T EDIT IT\n" + text[len(old_header):]
    return text


def verify_js(source_archive, expected_interface):
    run("node", "--version")
    run("moon", "fmt", "--check")
    if not source_archive:
        run("git", "diff", "--exit-code", "HEAD", "--", "pkg.generated.mbti")
    with TemporaryDirectory(prefix="api-", dir=ROOT / "_build") as temporary:
        copy = Path(temporary) / "source"
        shutil.copytree(
            ROOT, copy,
            ignore=shutil.ignore_patterns("_build", ".git", ".mooncakes", "pkg.generated.mbti"),
        )
        run("moon", "info", "--frozen", cwd=copy)
        actual = interface_text(copy / "pkg.generated.mbti")
        if actual != expected_interface:
            diff = unified_diff(expected_interface.splitlines(True), actual.splitlines(True),
                                fromfile="pkg.generated.mbti", tofile="moon info")
            raise SystemExit("Public API mismatch:\n" + "".join(diff))
    for name in ("verify_cli.py", "verify_oracle.py"):
        run(sys.executable, "-E", "-B", f"scripts/{name}")
    replay_options = ["--snapshot"] if source_archive else []
    run(sys.executable, "-E", "-B", "scripts/verify_history.py", *replay_options)
    with TemporaryDirectory(prefix="acceptance-", dir=ROOT / "_build") as temporary:
        package_root = ROOT
        if source_archive:
            # Parent ignore rules can make moon package produce an empty ZIP.
            # Set a repository boundary only in a disposable copy of the source.
            package_root = Path(temporary) / "source"
            shutil.copytree(
                ROOT, package_root,
                ignore=shutil.ignore_patterns("_build", ".git", ".mooncakes"),
            )
            run("git", "init", "--quiet", cwd=package_root)
        run("moon", "--target-dir", temporary, "package", "--frozen", cwd=package_root)
        archives = list((Path(temporary) / "publish").glob("*.zip"))
        if len(archives) != 1:
            raise RuntimeError(f"Expected one new package in {temporary}, found {len(archives)}")
        run(sys.executable, "-E", "-B", "scripts/verify_consumer.py", "--archive", str(archives[0]))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", choices=TARGETS, help="Check one backend instead of all four")
    parser.add_argument(
        "--source-archive", action="store_true",
        help="Verify an extracted source ZIP using its API and historical path snapshot",
    )
    args = parser.parse_args()
    targets = (args.target,) if args.target else TARGETS

    expected_interface = interface_text(ROOT / "pkg.generated.mbti")
    if args.source_archive:
        print("Source archive mode: replaying the bundled path snapshot.", flush=True)
    else:
        run("git", "rev-parse", "HEAD")
    run("moon", "version", "--all")
    for target in targets:
        for action in ("check", "build", "test"):
            run("moon", action, "--target", target, "--frozen", "--deny-warn")
    if "js" in targets:
        verify_js(args.source_archive, expected_interface)
    print(f"All release checks passed for {', '.join(targets)}.")


if __name__ == "__main__":
    main()
