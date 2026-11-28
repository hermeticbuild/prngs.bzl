"""Differential property tests against CPython's C-backed random.Random."""

from random import Random

import pytest
from hypothesis import example, given, strategies as st

from bazel.python.starlark_finder import StarlarkFail
from prngs import prngs


SEEDS = st.one_of(st.integers(), st.integers(-(1 << 2048), 1 << 2048))
WIDTHS = st.one_of(
    st.sampled_from([0, 1, 31, 32, 33, 63, 64, 65, 511, 512, 513]),
    st.integers(0, 1024),
)


@given(seed=SEEDS, count=st.integers(1250, 1600))
@example(seed=0, count=1250)
@example(seed=(1 << (624 * 32)) | 1, count=1250)
def test_words_across_state_refreshes(seed, count):
    rng = prngs.mt19937(seed)
    reference = Random(seed)
    for index in range(count):
        assert rng.getrandbits(32) == reference.getrandbits(32), index


@given(seed=SEEDS, widths=st.lists(WIDTHS, min_size=1, max_size=80))
@example(seed=-(1 << 64), widths=[0, 1, 31, 32, 33, 63, 64, 65, 513, 32])
@example(seed=(1 << 32) + 1, widths=[624 * 32 + 1, 0, 32])
def test_mixed_width_draws(seed, widths):
    rng = prngs.mt19937(seed)
    reference = Random(seed)
    for width in widths:
        assert rng.getrandbits(width) == reference.getrandbits(width)


@given(first_seed=SEEDS, second_seed=SEEDS, widths=st.lists(WIDTHS, min_size=1))
def test_interleaving_independent_generators(first_seed, second_seed, widths):
    first = prngs.mt19937(first_seed)
    second = prngs.mt19937(second_seed)
    first_reference = Random(first_seed)
    second_reference = Random(second_seed)

    for width in widths:
        assert first.getrandbits(width) == first_reference.getrandbits(width)
        assert second.getrandbits(32) == second_reference.getrandbits(32)


@pytest.mark.parametrize("seed", [None, "42", True, 1.5])
def test_invalid_seed(seed):
    with pytest.raises(StarlarkFail, match="seed must be an int"):
        prngs.mt19937(seed)


@pytest.mark.parametrize("width", [-1, None, "32", True, 1.5])
def test_invalid_width_leaves_state_unchanged(width):
    rng = prngs.mt19937(0)
    with pytest.raises(StarlarkFail, match="bit count must be a non-negative int"):
        rng.getrandbits(width)
    assert rng.getrandbits(32) == Random(0).getrandbits(32)
