#!/usr/bin/env python3
"""Compare Bazel, starlark-rs, and optimized native 64-bit draws."""

import argparse
import csv
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import time


BENCH = Path(__file__).resolve().parent
ROOT = BENCH.parent
LOAD = re.compile(r'load\("([^"]+)"')
CHECKSUM = re.compile(r"(?m)^checksum=([0-9]+)$")


def stage(dest):
    """Translate Bazel load labels to file paths for the starlark-rs CLI."""

    def resolve(label, package):
        if label == "@prngs.bzl":
            return "prngs.bzl"
        if label.startswith("//"):
            parent, name = label[2:].split(":")
            return (Path(parent) / name).as_posix()
        if label.startswith(":"):
            return (package / label[1:]).as_posix()
        raise ValueError(f"unsupported load label {label!r}")

    for path in [ROOT / "prngs.bzl", *ROOT.glob("src/*.bzl"), BENCH / "workload.bzl"]:
        relative = path.relative_to(ROOT)
        target = dest / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        source = path.read_text()
        source = LOAD.sub(lambda m: f'load("{resolve(m[1], relative.parent)}"', source)
        target.write_text(source)


def command(args, cwd, capture=False):
    try:
        return subprocess.run(
            args, cwd=cwd, check=True, capture_output=capture, text=True
        )
    except subprocess.CalledProcessError as error:
        if error.stderr:
            print(error.stderr, end="", file=sys.stderr)
        raise


def bazel(args):
    command(
        [
            "bazel", "build", "//:results",
            f"--repo_env=PRNGS_BENCH_RUN={time.time_ns()}",
            f"--repo_env=PRNGS_BENCH_SEEDS={args.seeds}",
            f"--repo_env=PRNGS_BENCH_DRAWS={args.draws}",
            f"--repo_env=PRNGS_BENCH_REPEAT={args.repeat}",
        ],
        BENCH,
    )
    return rows((BENCH / "bazel-bin/results.tsv").read_text())


def native(args, target):
    command(
        [
            "cargo", "build", "--quiet", "--release", "--locked",
            "--manifest-path", str(BENCH / "native/Cargo.toml"),
            "--target-dir", str(target),
        ],
        BENCH,
    )
    result = command(
        [
            str(target / "release/prngs-native-benchmark"),
            str(args.seeds), str(args.draws), str(args.repeat),
        ],
        BENCH,
        capture=True,
    )
    return rows(result.stdout)


def rows(text):
    return {
        row["generator"]: {
            mode: (float(row[f"{mode}_ns"]), int(row[f"{mode}_checksum"]))
            for mode in ("seed", "draw")
        }
        for row in csv.DictReader(text.splitlines(), delimiter="\t")
    }


def rust_starlark(args, stage_dir, algorithms):
    stage(stage_dir)
    script = stage_dir / "sample.star"

    def sample(algorithm, mode, count):
        setup = f'create = GENERATORS["{algorithm}"]\n'
        if mode == "draw":
            setup += "rng = create(1)\nrng.getrandbits(64)\n"
            checksum = f"stream_checksum(rng.getrandbits, {count})"
        else:
            checksum = f"seed_checksum(create, {count})"
        script.write_text(
            'load("benchmark/workload.bzl", "GENERATORS", "seed_checksum", "stream_checksum")\n'
            + setup
            + f'print("checksum=%s" % {checksum})\n'
        )
        start = time.perf_counter_ns()
        result = command([args.starlark, script.name], stage_dir, capture=True)
        elapsed = time.perf_counter_ns() - start
        match = CHECKSUM.search(result.stderr)
        if not match:
            raise ValueError(f"starlark-rs did not print a checksum:\n{result.stderr}")
        return elapsed, int(match[1])

    results = {}
    for name in algorithms:
        results[name] = {}
        for mode, count in [("seed", args.seeds), ("draw", args.draws)]:
            overhead = min(sample(name, mode, 0)[0] for _ in range(args.repeat))
            elapsed, checksum = min(
                sample(name, mode, count) for _ in range(args.repeat)
            )
            results[name][mode] = ((elapsed - overhead) / count, checksum)
    return results


def compare(bazel_rows, rust_rows, native_rows):
    for interpreter, measured_rows in [("Bazel", bazel_rows), ("starlark-rs", rust_rows)]:
        if measured_rows.keys() != native_rows.keys():
            raise ValueError(f"{interpreter} and native timed different generators")
        for name, modes in measured_rows.items():
            for mode, (elapsed, actual) in modes.items():
                expected = native_rows[name][mode][1]
                if actual != expected:
                    raise ValueError(
                        f"{interpreter} {name} {mode} checksum {actual:x}, "
                        f"expected {expected:x}"
                    )
                if elapsed <= 0 or native_rows[name][mode][0] <= 0:
                    raise ValueError(f"{interpreter} {name} {mode} timing below clock overhead")

    for mode, title in [
        ("seed", "Construction and first 64-bit draw"),
        ("draw", "64-bit draw from an existing generator"),
    ]:
        print(f"\n### {title}\n")
        print("| Generator | Bazel | starlark-rs | Native | Bazel vs native |")
        print("| --- | ---: | ---: | ---: | ---: |")
        for name, modes in bazel_rows.items():
            bazel_ns = modes[mode][0]
            rust_ns = rust_rows[name][mode][0]
            native_ns = native_rows[name][mode][0]
            print(
                f"| {name} | {bazel_ns:,.0f} ns | {rust_ns:,.0f} ns | "
                f"{native_ns:,.2f} ns | {bazel_ns / native_ns:,.0f}× |"
            )


def positive(argument):
    value = int(argument)
    if value <= 0:
        raise argparse.ArgumentTypeError("must be positive")
    return value


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--starlark", default="starlark", help="path to starlark-rs CLI")
    parser.add_argument("--seeds", type=positive, default=2048)
    parser.add_argument("--draws", type=positive, default=16384)
    parser.add_argument("--repeat", type=positive, default=5)
    args = parser.parse_args()
    path = shutil.which(args.starlark)
    if path is None:
        parser.error(f"cannot find starlark-rs CLI {args.starlark!r}")
    args.starlark = str(Path(path).resolve())

    scratch = ROOT / ".tmp"
    scratch.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=scratch, prefix="benchmark-") as directory:
        directory = Path(directory)
        baseline = bazel(args)
        compiled = native(args, directory / "native")
        interpreted = rust_starlark(args, directory / "stage", baseline)

    cpu = next(
        (
            line.partition(":")[2].strip()
            for line in Path("/proc/cpuinfo").read_text().splitlines()
            if line.startswith("model name")
        ),
        platform.processor(),
    )
    print(f"CPU {cpu}")
    for tool in ["bazel", args.starlark, "rustc"]:
        print(command([tool, "--version"], BENCH, capture=True).stdout.strip())
    print(f"Best of {args.repeat} runs with {args.seeds:,} seeds and {args.draws:,} draws.")
    compare(baseline, interpreted, compiled)


if __name__ == "__main__":
    main()
