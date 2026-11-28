"""Checks reference outputs in Bazel's Starlark interpreter."""

load("@bazel_skylib//rules:diff_test.bzl", "diff_test")
load("@bazel_skylib//rules:write_file.bzl", "write_file")
load("//:prngs.bzl", "prngs")

# (seed, number of 32-bit draws to skip, [(width, expected), ...]).
# Generated with CPython random.Random(seed).getrandbits(width).
_MT19937_VECTORS = [
    (0, 0, [
        (0, 0),
        (1, 1),
        (31, 0x314fb7df),
        (32, 0xc2094cac),
        (33, 0xe3e70682),
        (64, 0x42485e3a0a5d2f34),
        (65, 0x82e2e662f728b4fa),
        (513, 0x123c6612f4826867323a7711a8133287637ebdcd9e87a1613e443df789558867f5ba91faf7a024204f7c1bd874da5e709d4713d60c8a70639eb1167b367a9c378),
    ]),
    (-0x123456789abcdef0012345678, 0, [
        (32, 0xca6be9b1),
        (33, 0x7173369e),
        (0, 0),
        (32, 0x5a3292ff),
        (65, 0x1e5741ef80c2d2162),
    ]),
    # The recurrence begins reading updated state words at index 624 - 397.
    (5489, 226, [
        (32, 0x75b87362),
        (32, 0x0c3f9817),
        (32, 0xddea15a8),
        (32, 0x38cabb23),
    ]),
    # The 33- and 64-bit draws straddle the first two state refreshes.
    (5489, 622, [
        (32, 0x741fd105),
        (33, 0x19636c711),
        (0, 0),
        (31, 0x5c0a0873),
        (32, 0xa768171a),
    ]),
    (5489, 1247, [
        (64, 0x029216c455d13795),
        (32, 0x7c33fc4d),
        (32, 0xedbeefed),
    ]),
]

# (description, generator constructor, word width, expected words).
_WORD_VECTORS = [
    # Rust rand_xoshiro 0.7.0 with seed_from_u64.
    ("splitmix64(0)", lambda: prngs.splitmix64(0), 64, [
        0xe220a8397b1dcdaf,
        0x6e789e6aa1b965f4,
        0x06c45d188009454f,
        0xf88bb8a8724c81ec,
    ]),
    ("splitmix64(max seed)", lambda: prngs.splitmix64(0xffffffffffffffff), 64, [
        0xe4d971771b652c20,
        0xe99ff867dbf682c9,
        0x382ff84cb27281e9,
    ]),
    ("xoshiro256pp(0)", lambda: prngs.xoshiro256pp(0), 64, [
        0x53175d61490b23df,
        0x61da6f3dc380d507,
        0x5c0fdf91ec9a7bfc,
        0x02eebf8c3bbe5e1a,
    ]),
    ("xoshiro256pp(0xfedcba9876543210)", lambda: prngs.xoshiro256pp(0xfedcba9876543210), 64, [
        0x0e7be8d96d5bf4e40,
        0xf454c993ecfd7ce7,
        0xdb7993c730a6a23f,
        0xc3428c9a6b712d22,
    ]),
    # Marsaglia, Xorshift RNGs, with uint32_t arithmetic.
    ("xorshift32(1)", lambda: prngs.xorshift32(1), 32, [
        0x00042021,
        0x04080601,
        0x9dcca8c5,
        0x1255994f,
    ]),
    ("xorshift32(max seed)", lambda: prngs.xorshift32(0xffffffff), 32, [
        0x0003e01f,
        0xfc07fdff,
        0x74bb9843,
        0xf1cc88da,
    ]),
    # The PCG minimal C library's pcg32-demo, initial state 42, sequence 54.
    ("pcg32(42, 54)", lambda: prngs.pcg32(42, 54), 32, [
        0xa15c02b7,
        0x7b47f409,
        0xba1d3330,
        0x83d2f293,
        0xbfa4784b,
        0xcbed606e,
    ]),
    # Random123 tests/kat_vectors, followed by RandomGen's next block.
    ("philox4x32_10(0, 0)", lambda: prngs.philox4x32_10(0, 0), 32, [
        0x6627e8d5,
        0xe169c58d,
        0xbc57ac4c,
        0x9b00dbd8,
        0xf8e4cca4,
        0x5cb200db,
    ]),
    ("philox4x32_10(pi digits)", lambda: prngs.philox4x32_10(0x299f31d0a4093822, 0x0370734413198a2e85a308d3243f6a88), 32, [
        0xd16cfe09,
        0x94fdcceb,
        0x5001e420,
        0x24126ea1,
    ]),
    ("philox4x32_10(max seed and counter)", lambda: prngs.philox4x32_10((1 << 64) - 1, (1 << 128) - 1), 32, [
        0x408f276d,
        0x41c83b0e,
        0xa20bc7c6,
        0x6d5451fd,
        0x72a47709,
        0x15474739,
    ]),
    # Rust rand_chacha 0.9.0, including a 64-bit block counter rollover.
    ("chacha12(0)", lambda: prngs.chacha12(0), 32, [
        0x6a9af49b,
        0x53f95507,
        0x12ce1f81,
        0xd583265f,
    ]),
    ("chacha12(max seed, stream and counter)", lambda: prngs.chacha12((1 << 256) - 1, (1 << 64) - 1, (1 << 64) - 1), 32, [
        0xbf1c4886,
        0x5b248d57,
        0xa8b174c0,
        0x853b2cf9,
        0xcec6b989,
        0x374e0b3d,
        0xc913a67a,
        0x28511a1d,
        0x3c6594bf,
        0xa27d0037,
        0x8688e6bb,
        0xf405efd2,
        0x90f0e850,
        0x4f0b66f1,
        0xf10406d9,
        0xce983360,
        0xda88bf04,
        0x227ae4e8,
    ]),
]

def prngs_known_answer_test(name):
    # type: (str) -> None
    """Defines a diff test against the known answers.

    Args:
        name: Name of the Bazel test target.
    """
    expected = []
    actual = []
    vectors = [
        ("mt19937({})".format(seed), prngs.mt19937(seed), skip, draws)
        for seed, skip, draws in _MT19937_VECTORS
    ]
    vectors.extend([
        (description, create(), 0, [(width, word) for word in words])
        for description, create, width, words in _WORD_VECTORS
    ])
    for description, rng, skip, draws in vectors:
        for _ in range(skip):
            rng.getrandbits(32)
        for index, (width, answer) in enumerate(draws):
            label = "{} skip={} draw={} width={}".format(description, skip, index, width)
            expected.append("%s: %x" % (label, answer))
            actual.append("%s: %x" % (label, rng.getrandbits(width)))

    write_file(
        name = name + "_actual",
        out = name + ".actual.txt",
        content = actual,
    )
    write_file(
        name = name + "_expected",
        out = name + ".expected.txt",
        content = expected,
    )
    diff_test(
        name = name,
        file1 = name + "_expected",
        file2 = name + "_actual",
    )
