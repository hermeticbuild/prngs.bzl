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
native implementations. [CPython reference](https://github.com/python/cpython/blob/3.14/Modules/_randommodule.c), [RandomGen references](https://bashtage.github.io/randomgen/bit_generators/index.html)

```shell
uv run --locked --group test python -m bazel.python.pytest_shim -p bazel.python.starlark_finder tests
```
