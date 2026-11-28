"""Blackman and Vigna's xoshiro256++ with SplitMix64 seeding."""

load(":source.bzl", "MASK64", "rotl", "word_source")
load(":splitmix64.bzl", "splitmix64")

def xoshiro256pp(seed):
    # type: (int) -> struct[{"getrandbits": Callable[[int], int]}]
    """Creates a xoshiro256++ generator.

    Args:
        seed: Unsigned 64-bit seed expanded into four words by SplitMix64.

    Returns:
        A generator with a getrandbits(k) method.
    """
    seeder = splitmix64(seed)
    state = [seeder.getrandbits(64) for _ in range(4)]

    def next_word():
        # type: () -> int
        rotated = rotl((state[0] + state[3]) & MASK64, 23, 64, MASK64)
        result = (rotated + state[0]) & MASK64
        shifted = (state[1] << 17) & MASK64

        state[2] ^= state[0]
        state[3] ^= state[1]
        state[1] ^= state[2]
        state[0] ^= state[3]
        state[2] ^= shifted
        state[3] = rotl(state[3], 45, 64, MASK64)
        return result

    return word_source(next_word, 64)
