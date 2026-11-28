"""Measures seed setup and stream draws in Bazel's Starlark interpreter."""

load(":workload.bzl", "GENERATORS", "seed_checksum", "stream_checksum")

# type _Factory = Callable[[int], struct[{"getrandbits": Callable[[int], int]}]]

def _now_ns(ctx):
    # type: (repository_ctx) -> int
    result = ctx.execute(["date", "+%s%N"])
    if result.return_code != 0:
        fail("date failed: " + result.stderr)
    return int(result.stdout.strip())

def _seeds_ns(ctx, create, count):
    # type: (repository_ctx, _Factory, int) -> tuple[int, int]
    start = _now_ns(ctx)
    checksum = seed_checksum(create, count)
    return (_now_ns(ctx) - start, checksum)

def _draws_ns(ctx, create, count):
    # type: (repository_ctx, _Factory, int) -> tuple[int, int]
    rng = create(1)
    rng.getrandbits(64)
    start = _now_ns(ctx)
    checksum = stream_checksum(rng.getrandbits, count)
    return (_now_ns(ctx) - start, checksum)

def _setting(ctx, name, default):
    # type: (repository_ctx, str, int) -> int
    raw = ctx.getenv(name)
    value = default if raw == None else int(raw)
    if value <= 0:
        fail(name + " must be positive")
    return value

def _results_impl(ctx):
    # type: (repository_ctx) -> None
    ctx.getenv("PRNGS_BENCH_RUN")
    seeds = _setting(ctx, "PRNGS_BENCH_SEEDS", 2048)
    draws = _setting(ctx, "PRNGS_BENCH_DRAWS", 16384)
    repeat = _setting(ctx, "PRNGS_BENCH_REPEAT", 5)
    rows = ["generator\tseed_ns\tdraw_ns\tseed_checksum\tdraw_checksum"]
    for name, create in GENERATORS.items():
        seed_overhead = min([_seeds_ns(ctx, create, 0)[0] for _ in range(repeat)])
        draw_overhead = min([_draws_ns(ctx, create, 0)[0] for _ in range(repeat)])
        seed_time, seed_check = min([_seeds_ns(ctx, create, seeds) for _ in range(repeat)])
        draw_time, draw_check = min([_draws_ns(ctx, create, draws) for _ in range(repeat)])
        rows.append("{}\t{}\t{}\t{}\t{}".format(
            name,
            (seed_time - seed_overhead) // seeds,
            (draw_time - draw_overhead) // draws,
            seed_check,
            draw_check,
        ))

    ctx.file("results.tsv", "\n".join(rows) + "\n")
    ctx.file("BUILD.bazel", 'exports_files(["results.tsv"])\n')

_results = repository_rule(implementation = _results_impl)

def _bench_impl(ctx):
    # type: (module_ctx) -> extension_metadata
    _results(name = "prngs_bench_results")
    return ctx.extension_metadata(reproducible = False)

bench = module_extension(implementation = _bench_impl)
