"""ChaCha12 in the 64-bit counter and 64-bit stream layout of rand_chacha."""

load(":source.bzl", "MASK32", "block_source", "check_uint", "rotl")

_CONSTANTS = [0x61707865, 0x3320646e, 0x79622d32, 0x6b206574]

def _quarter_round(words, a, b, c, d):
    # type: (list[int], int, int, int, int) -> None
    words[a] = (words[a] + words[b]) & MASK32
    words[d] = rotl(words[d] ^ words[a], 16, 32, MASK32)
    words[c] = (words[c] + words[d]) & MASK32
    words[b] = rotl(words[b] ^ words[c], 12, 32, MASK32)
    words[a] = (words[a] + words[b]) & MASK32
    words[d] = rotl(words[d] ^ words[a], 8, 32, MASK32)
    words[c] = (words[c] + words[d]) & MASK32
    words[b] = rotl(words[b] ^ words[c], 7, 32, MASK32)

def chacha12(seed, stream = 0, counter = 0):
    # type: (int, int, int) -> struct[{"getrandbits": Callable[[int], int]}]
    """Creates a ChaCha12 generator.

    Args:
        seed: Unsigned 256-bit key, interpreted as 32 little-endian bytes.
        stream: Unsigned 64-bit stream identifier.
        counter: Unsigned 64-bit starting block counter.

    Returns:
        A generator with a getrandbits(k) method. Each block has sixteen words.
    """
    check_uint(seed, 256, "seed")
    check_uint(stream, 64, "stream")
    check_uint(counter, 64, "counter")
    prefix = _CONSTANTS + [(seed >> (32 * i)) & MASK32 for i in range(8)]
    nonce = [stream & MASK32, stream >> 32]

    def block_at(index):
        # type: (int) -> list[int]
        initial = prefix + [index & MASK32, index >> 32] + nonce
        words = list(initial)
        for _ in range(6):
            # Column rounds followed by diagonal rounds.
            _quarter_round(words, 0, 4, 8, 12)
            _quarter_round(words, 1, 5, 9, 13)
            _quarter_round(words, 2, 6, 10, 14)
            _quarter_round(words, 3, 7, 11, 15)
            _quarter_round(words, 0, 5, 10, 15)
            _quarter_round(words, 1, 6, 11, 12)
            _quarter_round(words, 2, 7, 8, 13)
            _quarter_round(words, 3, 4, 9, 14)
        return [(word + start) & MASK32 for word, start in zip(words, initial)]

    return block_source(block_at, 16, counter, 64)
