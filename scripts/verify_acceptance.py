"""Reproduce the release checks from a full Git checkout and local MoonBit toolchain."""
from pathlib import Path
import subprocess
import sys

from verify_consumer import MODULE, VERSION


ROOT = Path(__file__).resolve().parents[1]


def run(*args):
    print("+", *args, flush=True)
    subprocess.run(args, cwd=ROOT, check=True)


def main():
    run("git", "rev-parse", "HEAD")
    run("moon", "version", "--all")
    run("node", "--version")
    for target in ("js", "native", "wasm", "wasm-gc"):
        for action in ("check", "build", "test"):
            run("moon", action, "--target", target, "--frozen", "--deny-warn")
    run("moon", "fmt", "--check")
    run("moon", "info")
    run("git", "diff", "--exit-code", "--", "pkg.generated.mbti")
    for name in ("verify_cli.py", "verify_oracle.py", "verify_history.py"):
        run(sys.executable, "-B", f"scripts/{name}")
    run("moon", "package", "--frozen")
    archive = f"_build/publish/{MODULE.replace('/', '-')}-{VERSION}.zip"
    run(sys.executable, "-B", "scripts/verify_consumer.py", "--archive", archive)
    print(f"All release checks passed for {MODULE}@{VERSION}.")


if __name__ == "__main__":
    main()
