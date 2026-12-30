"""Compare repeated plan calls in JS release builds of two Git revisions."""
import argparse
from pathlib import Path
import re
from statistics import median
import subprocess
import tempfile
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]

PLAN_BENCHMARK = '''///|
extern "js" fn clock_ms() -> Double =
  #| () => performance.now()

///|
fn measure(graph : @impact.Graph, input : Array[String], iterations : Int, expected : Int) -> Double raise {
  let start = clock_ms()
  for _ in 0..<iterations {
    let plan = graph.plan(input)
    let mut count = 0
    for stage in plan.stages {
      count += stage.length()
    }
    assert_true(count == expected)
  }
  clock_ms() - start
}

///|
fn main {
  let tasks : Array[@impact.Task] = [
    { id: "compiler", depends_on: [], watches: [] },
    { id: "build", depends_on: ["compiler"], watches: ["src/"] },
    { id: "test", depends_on: ["build"], watches: [] },
  ]
  for index in 0..<7997 {
    tasks.push({ id: "unrelated-" + index.to_string(), depends_on: [], watches: ["all/"] })
  }
  let graph = @impact.Graph::new(tasks)
  let shared = Array::makei(1000, i => "all/" + i.to_string())
  ignore(measure(graph, ["src/Main.mbt"], 40, 3))
  ignore(measure(graph, ["all/input"], 10, 7997))
  println("sparse=" + measure(graph, ["src/Main.mbt"], 3000, 3).to_string())
  println("dense=" + measure(graph, ["all/input"], 35, 7997).to_string())
  println("shared=" + measure(graph, shared, 3, 7997).to_string())
}
'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", help="Git revision for the baseline")
    parser.add_argument("candidate", help="Git revision for the optimization")
    args = parser.parse_args()
    bench = ROOT / "_build" / "plan-benchmark"
    bench.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=bench) as temp:
        root = Path(temp)
        launch = []
        command = ["moon", "run", "--target", "js", "--release", "--deny-warn", "."]
        for variant, revision in (("baseline", args.baseline), ("candidate", args.candidate)):
            zip_path = root / f"{variant}.zip"
            reference = subprocess.check_output(
                ["git", "rev-parse", "--verify", "--end-of-options", f"{revision}^{{commit}}"],
                cwd=ROOT, text=True,
            ).strip()
            subprocess.run(
                ["git", "archive", "--format=zip", f"--output={zip_path}", reference],
                cwd=ROOT, check=True,
            )
            work = root / variant
            module = work / "source"
            module.mkdir(parents=True)
            with ZipFile(zip_path) as archive:
                archive.extractall(module)
            consumer = work / "consumer"
            consumer.mkdir()
            (work / "moon.work").write_text('members = ["source", "consumer"]\n', encoding="utf-8")
            (consumer / "moon.mod").write_text(
                'name = "verification/benchmark"\nimport {\n  "sssssurf/moon-impact-plan@0.0.0",\n}\n',
                encoding="utf-8",
            )
            subprocess.run(["moon", "work", "sync"], cwd=consumer, check=True)
            (consumer / "moon.pkg").write_text(
                'import {\n  "sssssurf/moon-impact-plan" @impact,\n}\n\npkgtype(kind: "executable")\n',
                encoding="utf-8",
            )
            (consumer / "main.mbt").write_text(PLAN_BENCHMARK, encoding="utf-8")
            warmup = subprocess.run(
                command, cwd=consumer, capture_output=True, encoding="utf-8", timeout=60,
            )
            if warmup.returncode:
                raise RuntimeError(warmup.stderr + warmup.stdout)
            launch.append((variant, consumer))
        times = {variant: {"sparse": [], "dense": [], "shared": []} for variant, _ in launch}
        for run in range(5):
            for variant, consumer in (launch if run % 2 == 0 else reversed(launch)):
                result = subprocess.run(
                    command, cwd=consumer, capture_output=True, encoding="utf-8",
                    timeout=60, check=True,
                )
                for mode, value in re.findall(r"^(sparse|dense|shared)=([0-9.]+)$", result.stdout, re.M):
                    times[variant][mode].append(float(value))
        for variant, by_mode in times.items():
            for mode, values in by_mode.items():
                if len(values) != 5:
                    raise RuntimeError(f"Expected five {mode} measurements for {variant}: {values}")
                runs = ", ".join(f"{value:.2f}" for value in values)
                print(f"{variant} {mode} median {median(values):.2f} ms, runs [{runs}]")


if __name__ == "__main__":
    main()
