"""Random123 Philox4x32 with ten rounds."""

load(":source.bzl", "MASK32", "block_source", "check_uint")

def philox4x32_10(seed, counter = 0):
    # type: (int, int) -> struct[{"getrandbits": Callable[[int], int]}]
    """Creates a Philox4x32-10 generator at the given block counter.

    Args:
        seed: Unsigned 64-bit key.
        counter: Unsigned 128-bit starting block counter.

    Returns:
        A generator with a getrandbits(k) method. Each block has four words,
        so counter = n // 4 seeks to the block containing word n.
    """
    check_uint(seed, 64, "seed")
    check_uint(counter, 128, "counter")

    def block_at(index):
        # type: (int) -> list[int]
        # type: list[int]
        words = [(index >> (32 * i)) & MASK32 for i in range(4)]
        key0 = seed & MASK32
        key1 = seed >> 32
        for _ in range(10):
            product0 = 0xd2511f53 * words[0]
            product1 = 0xcd9e8d57 * words[2]
            words = [
                (product1 >> 32) ^ words[1] ^ key0,
                product1 & MASK32,
                (product0 >> 32) ^ words[3] ^ key1,
                product0 & MASK32,
            ]
            key0 = (key0 + 0x9e3779b9) & MASK32
            key1 = (key1 + 0xbb67ae85) & MASK32
        return words

    return block_source(block_at, 4, counter, 128)
