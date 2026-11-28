"""Differential and arithmetic properties of the compact PRNGs."""

import pytest
from hypothesis import example, given, strategies as st
from randomgen import PCG32, ChaCha, Philox, Xoshiro256

from bazel.python.starlark_finder import StarlarkFail
from prngs import prngs


MASK64 = (1 << 64) - 1
MASK128 = (1 << 128) - 1
UINT64 = st.integers(0, MASK64)
WIDTHS = st.lists(st.integers(0, 600), min_size=1, max_size=30)
WORD_COUNTS = st.integers(2, 64)

# Marsaglia's C recurrence evaluated on each input 1 << bit.
XORSHIFT32_BASIS = (
    0x00042021, 0x00084042, 0x00108084, 0x00210108,
    0x00420231, 0x00840462, 0x010808C4, 0x02101188,
    0x04202310, 0x08404620, 0x10808C40, 0x21011880,
    0x42023100, 0x84046200, 0x0808C400, 0x10118800,
    0x20231000, 0x40462021, 0x808C4042, 0x01080084,
    0x02100108, 0x04200210, 0x08400420, 0x10800840,
    0x21001080, 0x42002100, 0x84004200, 0x08008400,
    0x10010800, 0x20021000, 0x40042000, 0x80084000,
)

SPLITMIX_INVERSE_FIRST = pow(0xBF58476D1CE4E5B9, -1, 1 << 64)
SPLITMIX_INVERSE_SECOND = pow(0x94D049BB133111EB, -1, 1 << 64)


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


def undo_right_xor(word, shift):
    result = 0
    for offset in range(0, 64, shift):
        result ^= word >> offset
    return result


@given(seed=UINT64, count=WORD_COUNTS)
def test_splitmix64_recovers_arithmetic_progression(seed, count):
    rng = prngs.splitmix64(seed)
    for index in range(1, count + 1):
        # Invert the output permutation and compare with the closed form
        # of the state progression.
        word = undo_right_xor(rng.getrandbits(64), 31)
        word = undo_right_xor((word * SPLITMIX_INVERSE_SECOND) & MASK64, 27)
        state = undo_right_xor((word * SPLITMIX_INVERSE_FIRST) & MASK64, 30)
        assert state == (seed + index * 0x9E3779B97F4A7C15) & MASK64


@given(seed=UINT64, count=WORD_COUNTS)
def test_xoshiro256pp(seed, count):
    seeder = prngs.splitmix64(seed)
    reference = Xoshiro256(seed=0)
    state = reference.state
    state["s"] = [seeder.getrandbits(64) for _ in range(4)]
    reference.state = state
    rng = prngs.xoshiro256pp(seed)

    # RandomGen's xoshiro256** has the same state transition as ++.
    for _ in range(count):
        first, _, _, last = map(int, reference.state["s"])
        wrapped = (first + last) & MASK64
        high, low = divmod(wrapped * (1 << 23), 1 << 64)
        assert rng.getrandbits(64) == (first + low + high) & MASK64
        reference.random_raw()


@given(seed=st.integers(1, (1 << 32) - 1), count=WORD_COUNTS)
def test_xorshift32(seed, count):
    rng = prngs.xorshift32(seed)
    expected = seed
    for _ in range(count):
        # The transition is linear over GF(2). XOR the C outputs for the
        # set bits to compute a full transition from the basis vectors.
        word = 0
        for bit, output in enumerate(XORSHIFT32_BASIS):
            if expected & (1 << bit):
                word ^= output
        expected = word
        assert rng.getrandbits(32) == expected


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
