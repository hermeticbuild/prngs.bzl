"""The workload shared by Bazel and starlark-rs."""

load("@prngs.bzl", "prngs")

GENERATORS = {
    "splitmix64": prngs.splitmix64,
    "mt19937": prngs.mt19937,
    "pcg32": prngs.pcg32,
    "xorshift32": prngs.xorshift32,
    "xoshiro256pp": prngs.xoshiro256pp,
    "philox4x32_10": prngs.philox4x32_10,
    "chacha12": prngs.chacha12,
}

def seed_checksum(create, count):
    # type: (Callable[[int], struct[{"getrandbits": Callable[[int], int]}]], int) -> int
    """XORs the first 64-bit draw for each seed from 1 through count.

    Args:
        create: The generator constructor.
        count: Number of generators to construct and draw from.

    Returns:
        The checksum of all draws.
    """
    checksum = 0
    for seed in range(1, count + 1):
        checksum ^= create(seed).getrandbits(64)
    return checksum

def stream_checksum(draw, count):
    # type: (Callable[[int], int], int) -> int
    """XORs consecutive 64-bit draws from an initialized generator.

    Args:
        draw: The generator's getrandbits method.
        count: Number of draws.

    Returns:
        The checksum of all draws.
    """
    checksum = 0
    for _ in range(count):
        checksum ^= draw(64)
    return checksum
