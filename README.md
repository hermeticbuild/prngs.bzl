# Pseudorandom number generators in Starlark

Use `prngs.bzl` to derive reproducible test seeds during Bazel analysis.
SplitMix64 is a good fit for expanding a small input such as a shard index
into a 64-bit seed. Every unsigned 64-bit input has a distinct first output.

```starlark
load("@prngs.bzl", "prngs")

def shard_seed(shard_index):
    return prngs.splitmix64(shard_index).getrandbits(64)
```

Pass the result to your test runner as a decimal string with
`str(shard_seed(shard_index))`. Starlark can use shard indices assigned by a
macro or rule. Bazel's automatic sharding supplies `TEST_SHARD_INDEX` to the
test process at runtime. [Bazel test sharding](https://bazel.build/reference/test-encyclopedia#test-sharding)

To use a local checkout, add the dependency and its path in your
`MODULE.bazel`.

```starlark
bazel_dep(name = "prngs.bzl", version = "0.0.0")
local_path_override(module_name = "prngs.bzl", path = "../prngs.bzl")
```

## Generators

| Constructor on `prngs` | Seed and stream convention | Word size |
| --- | --- | --- |
| `splitmix64(seed)` | Unsigned 64-bit seed | 64 |
| `mt19937(seed)` | Arbitrary integer, with CPython's magnitude-based seeding | 32 |
| `pcg32(seed, stream = 0)` | Unsigned 64-bit seed and 63-bit PCG stream selector | 32 |
| `xorshift32(seed)` | Nonzero unsigned 32-bit seed, with Marsaglia's (13, 17, 5) shifts | 32 |
| `xoshiro256pp(seed)` | Unsigned 64-bit seed expanded with four SplitMix64 draws | 64 |
| `philox4x32_10(seed, counter = 0)` | Unsigned 64-bit key and 128-bit block counter | 32 |
| `chacha12(seed, stream = 0, counter = 0)` | Unsigned 256-bit little-endian key, 64-bit stream ID, and 64-bit block counter | 32 |

Each constructor creates an independent generator. Call `getrandbits(k)` to
draw an integer in `[0, 2**k)`. A zero-width draw returns zero and leaves the
stream in place. Wider draws pack successive words from least significant to
most significant, taking the high bits of the last word if it is partial.
Create and consume each generator within the same Starlark evaluation.

Philox and ChaCha12 can start at a chosen block. Philox produces four 32-bit
words per block and ChaCha12 produces sixteen. The block counters wrap at
their stated widths. The streams are intended for reproducible tests.

## Performance

On an AMD Ryzen Threadripper 7970X, Bazel took **3.18 µs** to turn a shard
number into its first 64-bit SplitMix64 output. MT19937 took **642 µs** for
the same operation, including initialization of its 624-word state. With
the generator already initialized, Bazel took 1.8–13.2 µs per 64-bit draw.

These are per-operation times from the best of five runs on Bazel 9.3.0,
starlark-rs 0.14.2 (commit `4ab492790e`), and native Rust built in release
mode with rustc 1.98.1. The setup workload constructs a generator for each of
2,048 consecutive seeds and takes its first 64-bit output. The stream workload
takes 16,384 consecutive 64-bit outputs after one warm-up draw. The runner
subtracts the interpreter timing overhead and checks that all three backends
produce matching output checksums for each workload. [Native benchmark dependencies](benchmark/native/Cargo.toml)

### Construction and first 64-bit draw

| Generator | Bazel | starlark-rs | Native | Bazel vs native |
| --- | ---: | ---: | ---: | ---: |
| SplitMix64 | 3,180 ns | 1,862 ns | 1.26 ns | 2,530× |
| MT19937 | 642,425 ns | 540,833 ns | 2,747.03 ns | 234× |
| PCG32 | 7,463 ns | 4,190 ns | 1.47 ns | 5,070× |
| xorshift32 | 5,054 ns | 2,789 ns | 1.05 ns | 4,809× |
| xoshiro256++ | 11,838 ns | 7,829 ns | 4.52 ns | 2,617× |
| Philox4x32-10 | 12,402 ns | 9,744 ns | 10.02 ns | 1,238× |
| ChaCha12 | 79,787 ns | 62,421 ns | 67.61 ns | 1,180× |

### 64-bit draw from an existing generator

| Generator | Bazel | starlark-rs | Native | Bazel vs native |
| --- | ---: | ---: | ---: | ---: |
| SplitMix64 | 1,797 ns | 862 ns | 0.80 ns | 2,260× |
| MT19937 | 4,987 ns | 2,540 ns | 2.20 ns | 2,264× |
| PCG32 | 5,623 ns | 2,793 ns | 2.09 ns | 2,694× |
| xorshift32 | 4,285 ns | 2,023 ns | 2.50 ns | 1,711× |
| xoshiro256++ | 2,997 ns | 1,550 ns | 0.73 ns | 4,094× |
| Philox4x32-10 | 7,109 ns | 4,102 ns | 5.53 ns | 1,286× |
| ChaCha12 | 13,181 ns | 8,726 ns | 1.76 ns | 7,481× |

To reproduce on Linux, build the starlark-rs CLI from the measured revision.
That revision includes the fix that promotes overflowing shifts to big
integers. [starlark-rs shift fix](https://github.com/meta/starlark-rust/commit/4ab492790e)

```shell
cargo install --root .tmp/benchmark-tools --git https://github.com/meta/starlark-rust --rev 4ab492790e starlark_bin
python3 benchmark/run.py --starlark .tmp/benchmark-tools/bin/starlark
```

## Development

The module requires Bazel 8.2.0 or later. The generator sources have no
external dependencies.

```shell
bazel test //...
```

Bazel checks known-answer vectors for every generator in its own interpreter.
The Python harness imports the unchanged `.bzl` implementations through
`bazel/python/starlark_finder.py`. Hypothesis compares MT19937 with CPython's
`random.Random` and compares PCG32, Philox4x32-10, and ChaCha12 with RandomGen's
native implementations. The suite also checks xoshiro256++ against xoshiro256**'s
native state transition, xorshift32 against its C-derived transition matrix,
and SplitMix64 by reversing its output mixer. [CPython reference](https://github.com/python/cpython/blob/3.14/Modules/_randommodule.c), [RandomGen references](https://bashtage.github.io/randomgen/bit_generators/index.html)

```shell
uv run --locked --group test python -m bazel.python.pytest_shim -p bazel.python.starlark_finder tests
```

Run the consumer tests separately to check the public load without development
dependencies. The root test suite also runs Buildifier.

```shell
(cd examples && bazel test //...)
bazel run //bazel:buildifier
```
