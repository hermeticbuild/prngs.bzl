"""SplitMix64 with the reference Weyl increment and output mixer."""

load(":source.bzl", "MASK64", "check_uint", "word_source")

def splitmix64(seed):
    # type: (int) -> struct[{"getrandbits": Callable[[int], int]}]
    """Creates a SplitMix64 generator.

    Args:
        seed: Unsigned 64-bit initial state.

    Returns:
        A generator with a getrandbits(k) method.
    """
    check_uint(seed, 64, "seed")
    state = [seed]

    def next_word():
        # type: () -> int
        state[0] = (state[0] + 0x9e3779b97f4a7c15) & MASK64
        word = state[0]
        word = ((word ^ (word >> 30)) * 0xbf58476d1ce4e5b9) & MASK64
        word = ((word ^ (word >> 27)) * 0x94d049bb133111eb) & MASK64
        return word ^ (word >> 31)

    return word_source(next_word, 64)
