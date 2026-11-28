"""Deterministic pseudorandom number generation in pure Starlark."""

load("//src:chacha12.bzl", _chacha12 = "chacha12")
load("//src:mt19937.bzl", _mt19937 = "mt19937")
load("//src:pcg32.bzl", _pcg32 = "pcg32")
load("//src:philox4x32_10.bzl", _philox4x32_10 = "philox4x32_10")
load("//src:splitmix64.bzl", _splitmix64 = "splitmix64")
load("//src:xorshift32.bzl", _xorshift32 = "xorshift32")
load("//src:xoshiro256pp.bzl", _xoshiro256pp = "xoshiro256pp")

prngs = struct(
    chacha12 = _chacha12,
    mt19937 = _mt19937,
    pcg32 = _pcg32,
    philox4x32_10 = _philox4x32_10,
    splitmix64 = _splitmix64,
    xorshift32 = _xorshift32,
    xoshiro256pp = _xoshiro256pp,
)
