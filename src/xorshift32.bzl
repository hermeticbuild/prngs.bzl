"""Marsaglia's 32-bit xorshift generator with shifts 13, 17, and 5."""

load(":source.bzl", "MASK32", "check_uint", "word_source")

def xorshift32(seed):
    # type: (int) -> struct[{"getrandbits": Callable[[int], int]}]
    """Creates a xorshift32 generator.

    Args:
        seed: Nonzero unsigned 32-bit initial state.

    Returns:
        A generator with a getrandbits(k) method.
    """
    check_uint(seed, 32, "seed")
    if seed == 0:
        fail("seed must be nonzero for xorshift32")
    state = [seed]

    def next_word():
        # type: () -> int
        word = state[0]
        word ^= (word << 13) & MASK32
        word ^= word >> 17
        word ^= (word << 5) & MASK32
        state[0] = word
        return word

    return word_source(next_word, 32)
