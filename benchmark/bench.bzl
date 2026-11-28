"""Measures seed setup and stream draws in Bazel's Starlark interpreter."""

load("@prngs.bzl", "prngs")

# type _Source = struct[{"getrandbits": Callable[[int], int]}]
_GENERATORS = [
    ("splitmix64", prngs.splitmix64),
    ("mt19937", prngs.mt19937),
    ("pcg32", prngs.pcg32),
    ("xorshift32", prngs.xorshift32),
    ("xoshiro256pp", prngs.xoshiro256pp),
    ("philox4x32_10", prngs.philox4x32_10),
    ("chacha12", prngs.chacha12),
]

def _now_ns(ctx):
    # type: (repository_ctx) -> int
    result = ctx.execute(["date", "+%s%N"])
    if result.return_code != 0:
        fail("date failed: " + result.stderr)
    return int(result.stdout.strip())

def _seeds_ns(ctx, create, count):
    # type: (repository_ctx, Callable[[int], _Source], int) -> int
    start = _now_ns(ctx)
    for seed in range(1, count + 1):
        create(seed).getrandbits(64)
    return _now_ns(ctx) - start

def _draws_ns(ctx, create, count):
    # type: (repository_ctx, Callable[[int], _Source], int) -> int
    rng = create(1)
    rng.getrandbits(64)
    start = _now_ns(ctx)
    for _ in range(count):
        rng.getrandbits(64)
    return _now_ns(ctx) - start

def _results_impl(ctx):
    # type: (repository_ctx) -> None
    ctx.getenv("PRNGS_BENCH_RUN")
    seeds = 2048
    draws = 16384
    rows = ["generator\tseed and first 64 bits (ns)\t64-bit stream draw (ns)"]
    for name, create in _GENERATORS:
        overhead = min([_seeds_ns(ctx, create, 0) for _ in range(3)])
        seed_time = min([_seeds_ns(ctx, create, seeds) for _ in range(3)])
        draw_time = min([_draws_ns(ctx, create, draws) for _ in range(3)])
        rows.append("{}\t{}\t{}".format(
            name,
            max(0, seed_time - overhead) // seeds,
            max(0, draw_time - overhead) // draws,
        ))

    ctx.file("results.tsv", "\n".join(rows) + "\n")
    ctx.file("BUILD.bazel", 'exports_files(["results.tsv"])\n')

_results = repository_rule(implementation = _results_impl)

def _bench_impl(ctx):
    # type: (module_ctx) -> extension_metadata
    _results(name = "prngs_bench_results")
    return ctx.extension_metadata(reproducible = False)

bench = module_extension(implementation = _bench_impl)
