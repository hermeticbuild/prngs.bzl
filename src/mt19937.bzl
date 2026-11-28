"""MT19937 with CPython's integer seeding and getrandbits semantics."""

load(":source.bzl", "MASK32", "word_source")

# MT19937 by Makoto Matsumoto and Takuji Nishimura. See LICENSE.
_N = 624
_M = 397
_UPPER_MASK = 0x80000000
_LOWER_MASK = 0x7fffffff
_MATRIX_A = 0x9908b0df

def _initialize(seed):
    # type: (object) -> list[int]
    if type(seed) != "int":
        fail("seed must be an int")

    # CPython uses the magnitude as little-endian 32-bit seed words.
    # Hex chunks avoid interpreter limits on shifts by large counts.
    seed_hex = "%x" % (-seed if seed < 0 else seed)
    key = [int(seed_hex[max(0, end - 8):end], 16) for end in range(len(seed_hex), 0, -8)]

    # type: list[int]
    state = [19650218]
    for index in range(1, _N):
        previous = state[-1]
        state.append((1812433253 * (previous ^ (previous >> 30)) + index) & MASK32)

    # Run the two init_by_array mixing passes, carrying the last word to
    # state[0] on each wrap so the next iteration can read its predecessor.
    index = 1
    for step in range(max(_N, len(key))):
        key_index = step % len(key)
        previous = state[index - 1]
        mixed = state[index] ^ ((previous ^ (previous >> 30)) * 1664525)
        state[index] = (mixed + key[key_index] + key_index) & MASK32
        index += 1
        if index == _N:
            state[0] = state[_N - 1]
            index = 1

    for _ in range(_N - 1):
        previous = state[index - 1]
        mixed = state[index] ^ ((previous ^ (previous >> 30)) * 1566083941)
        state[index] = (mixed - index) & MASK32
        index += 1
        if index == _N:
            state[0] = state[_N - 1]
            index = 1

    # Ensure the initial state is nonzero.
    state[0] = _UPPER_MASK
    return state

def _twist(state):
    # type: (list[int]) -> None
    # Wrapped indices intentionally refer to words already updated in this pass.
    for index in range(_N):
        high = state[index] & _UPPER_MASK
        low = state[(index + 1) % _N] & _LOWER_MASK
        joined = high | low
        correction = _MATRIX_A if joined & 1 else 0
        state[index] = state[(index + _M) % _N] ^ (joined >> 1) ^ correction

def mt19937(seed):
    # type: (int) -> struct[{"getrandbits": Callable[[int], int]}]
    """Creates an independent, deterministic MT19937 generator.

    Args:
        seed: An integer seed. Its full magnitude initializes the state.

    Returns:
        A struct with getrandbits(k), which consumes ceil(k / 32) state words and
        returns an integer in [0, 2**k). A zero width returns 0 without drawing.
        Create and use the generator within the same Starlark evaluation.
    """
    state = _initialize(seed)
    cursor = [_N]

    def _next_word():
        # type: () -> int
        index = cursor[0]
        if index == _N:
            _twist(state)
            index = 0
        cursor[0] = index + 1

        word = state[index]
        word ^= word >> 11
        word ^= (word << 7) & 0x9d2c5680
        word ^= (word << 15) & 0xefc60000
        return word ^ (word >> 18)

    return word_source(_next_word, 32)
