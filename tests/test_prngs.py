"""Differential properties for PCG32, Philox4x32-10, and ChaCha12."""

import pytest
from hypothesis import example, given, strategies as st
from randomgen import PCG32, ChaCha, Philox

from bazel.python.starlark_finder import StarlarkFail
from prngs import prngs


MASK64 = (1 << 64) - 1
MASK128 = (1 << 128) - 1
UINT64 = st.integers(0, MASK64)
WIDTHS = st.lists(st.integers(0, 600), min_size=1, max_size=30)


def assert_matches_reference(rng, reference, widths):
    interface = reference.ctypes
    for width in widths:
        expected = 0
        for offset in range(0, width, 32):
            word = interface.next_uint32(interface.state)
            expected |= (word >> max(0, 32 - (width - offset))) << offset
        assert rng.getrandbits(width) == expected


@given(seed=UINT64, stream=st.integers(0, (1 << 63) - 1), widths=WIDTHS)
@example(seed=42, stream=54, widths=[0, 32, 33, 63, 32])
def test_pcg32(seed, stream, widths):
    reference = PCG32(seed=0)
    # Apply the minimal C API's two warm-up steps through RandomGen.
    state = reference.state
    state["state"] = {"state": 0, "inc": (stream << 1) | 1}
    reference.state = state
    reference.random_raw()
    state = reference.state
    state["state"]["state"] = (state["state"]["state"] + seed) & MASK64
    reference.state = state
    reference.random_raw()
    assert_matches_reference(prngs.pcg32(seed, stream), reference, widths)


@given(seed=UINT64, counter=st.integers(0, MASK128), widths=WIDTHS)
@example(seed=MASK64, counter=MASK128, widths=[0, 31, 128, 129, 1])
def test_philox4x32_10(seed, counter, widths):
    # RandomGen increments its counter before producing each block.
    reference = Philox(counter=(counter - 1) & MASK128, key=seed, number=4, width=32)
    assert_matches_reference(prngs.philox4x32_10(seed, counter), reference, widths)


@given(
    seed=st.integers(0, (1 << 256) - 1),
    stream=st.integers(0, (1 << 60) - 1),
    counter=st.integers(0, MASK64 - 64),
    widths=WIDTHS,
)
@example(seed=1 << 255, stream=1, counter=1 << 32, widths=[0, 31, 32, 33, 513, 1, 64])
def test_chacha12(seed, stream, counter, widths):
    # RandomGen uses a single 128-bit word position. The Rust known-answer
    # vectors also cover full-width stream IDs and 64-bit block rollover.
    reference = ChaCha(counter=16 * (counter | (stream << 64)), key=seed, rounds=12)
    assert_matches_reference(prngs.chacha12(seed, stream, counter), reference, widths)


@given(shards=st.lists(UINT64, min_size=2, max_size=40, unique=True))
@example(shards=[0, 1, 2, 3, 1 << 32, MASK64])
def test_splitmix64_shard_seeds(shards):
    def derive(shard):
        return prngs.splitmix64(shard).getrandbits(64)

    seeds = [derive(shard) for shard in shards]
    assert len(set(seeds)) == len(shards)
    assert [derive(shard) for shard in reversed(shards)] == seeds[::-1]


@pytest.mark.parametrize(
    ("name", "args", "message"),
    [
        ("splitmix64", (-1,), "seed must be an unsigned 64-bit int"),
        ("xoshiro256pp", (1 << 64,), "seed must be an unsigned 64-bit int"),
        ("xorshift32", (0,), "seed must be nonzero"),
        ("xorshift32", (1 << 32,), "seed must be an unsigned 32-bit int"),
        ("pcg32", (0, 1 << 63), "stream must be an unsigned 63-bit int"),
        ("philox4x32_10", (0, 1 << 128), "counter must be an unsigned 128-bit int"),
        ("chacha12", (1 << 256,), "seed must be an unsigned 256-bit int"),
        ("chacha12", (0, 1 << 64), "stream must be an unsigned 64-bit int"),
        ("chacha12", (0, 0, -1), "counter must be an unsigned 64-bit int"),
    ],
)
def test_invalid_constructor_arguments(name, args, message):
    with pytest.raises(StarlarkFail, match=message):
        getattr(prngs, name)(*args)
