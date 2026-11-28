"""Shared bit packing and fixed-width arithmetic for PRNG sources."""

MASK32 = (1 << 32) - 1
MASK64 = (1 << 64) - 1

def check_uint(value, bits, name):
    # type: (int, int, str) -> None
    """Checks that a caller-supplied argument fits in an unsigned word.

    Args:
        value: Argument to check.
        bits: Word width.
        name: Argument name used in the error message.
    """
    if type(value) != "int" or value < 0 or value >= (1 << bits):
        fail("%s must be an unsigned %d-bit int" % (name, bits))

def rotl(word, count, bits, mask):
    # type: (int, int, int, int) -> int
    """Rotates an unsigned word left by count bits.

    Args:
        word: An unsigned word.
        count: Rotation distance, less than bits.
        bits: Word width.
        mask: All ones in the given word width.

    Returns:
        The rotated word.
    """
    return ((word << count) | (word >> (bits - count))) & mask

def word_source(next_word, word_bits):
    # type: (Callable[[], int], int) -> struct[{"getrandbits": Callable[[int], int]}]
    """Wraps a stream of unsigned words in a getrandbits API.

    Args:
        next_word: Zero-argument function that returns and consumes a word.
        word_bits: Word width, which must be a multiple of four.

    Returns:
        A struct with a getrandbits(k) method.
    """

    def getrandbits(k):
        # type: (int) -> int
        if type(k) != "int" or k < 0:
            fail("bit count must be a non-negative int")
        if k == 0:
            return 0
        if k <= word_bits:
            return next_word() >> (word_bits - k)

        # Pack words least significant first. A partial final word uses its
        # high bits. Hex packing avoids large shifts and growing copies.
        chunks = []
        leading_bit = 1 << word_bits
        for index in range((k + word_bits - 1) // word_bits):
            bits = min(word_bits, k - index * word_bits)
            word = next_word() >> (word_bits - bits)

            # Force a fixed-width chunk since Starlark has no printf width.
            chunks.append(("%x" % (leading_bit | word))[1:])
        return int("".join(reversed(chunks)), 16)

    return struct(getrandbits = getrandbits)

def block_source(block_at, block_words, counter, counter_bits):
    # type: (Callable[[int], list[int]], int, int, int) -> struct[{"getrandbits": Callable[[int], int]}]
    """Wraps a counter-based sequence of blocks of 32-bit words.

    Args:
        block_at: Function of the block counter returning the block's words.
        block_words: Number of words per block.
        counter: Starting block counter.
        counter_bits: Width of the counter, which wraps on overflow.

    Returns:
        A struct with a getrandbits(k) method.
    """
    counter_mask = (1 << counter_bits) - 1
    position = [counter, block_words]

    # type: list[list[int]]
    block = [[]]

    def next_word():
        # type: () -> int
        index = position[1]
        if index == block_words:
            block[0] = block_at(position[0])
            position[0] = (position[0] + 1) & counter_mask
            index = 0
        position[1] = index + 1
        return block[0][index]

    return word_source(next_word, 32)
