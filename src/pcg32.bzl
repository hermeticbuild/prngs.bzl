"""PCG-XSH-RR 64/32 with the minimal C library's seeding convention."""

load(":source.bzl", "MASK32", "MASK64", "check_uint", "word_source")

_MULTIPLIER = 6364136223846793005

def pcg32(seed, stream = 0):
    # type: (int, int) -> struct[{"getrandbits": Callable[[int], int]}]
    """Creates a PCG32 generator.

    Args:
        seed: Unsigned 64-bit initial seed (initstate in the C reference).
        stream: Unsigned 63-bit stream selector (initseq in the C reference).

    Returns:
        A generator with a getrandbits(k) method.
    """
    check_uint(seed, 64, "seed")
    check_uint(stream, 63, "stream")
    increment = (stream << 1) | 1

    # Advance from zero, add the seed, then advance again.
    state = [((increment + seed) * _MULTIPLIER + increment) & MASK64]

    def next_word():
        # type: () -> int
        previous = state[0]
        state[0] = (previous * _MULTIPLIER + increment) & MASK64
        word = ((previous ^ (previous >> 18)) >> 27) & MASK32
        rotation = previous >> 59
        return ((word >> rotation) | (word << ((-rotation) & 31))) & MASK32

    return word_source(next_word, 32)
