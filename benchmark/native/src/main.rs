//! Native reference workloads for the Starlark benchmark.

use std::{hint::black_box, time::Instant};

use rand_chacha::ChaCha12Rng;
use rand_core::{RngCore, SeedableRng};
use rand_mt::Mt;
use rand_pcg::Pcg32;
use rand_philox::Philox;
use rand_xoshiro::{SplitMix64, Xoshiro256PlusPlus};

fn measure(repeat: usize, mut sample: impl FnMut() -> (u128, u64)) -> (u128, u64) {
    (0..repeat).map(|_| sample()).min().unwrap()
}

fn benchmark<F: FnMut() -> u64>(
    name: &str,
    create: impl Fn(u32) -> F,
    seeds: u32,
    draws: u32,
    repeat: usize,
) {
    let (seed_ns, seed_checksum) = measure(repeat, || {
        let start = Instant::now();
        let mut checksum = 0;
        for seed in 1..=seeds {
            checksum ^= create(black_box(seed))();
        }
        (start.elapsed().as_nanos(), black_box(checksum))
    });
    let (draw_ns, draw_checksum) = measure(repeat, || {
        let mut next = create(black_box(1));
        black_box(next());
        let start = Instant::now();
        let mut checksum = 0;
        for _ in 0..draws {
            checksum ^= next();
        }
        (start.elapsed().as_nanos(), black_box(checksum))
    });

    println!(
        "{name}\t{:.3}\t{:.3}\t{seed_checksum}\t{draw_checksum}",
        seed_ns as f64 / f64::from(seeds),
        draw_ns as f64 / f64::from(draws),
    );
}

fn main() {
    let args: Vec<_> = std::env::args().skip(1).collect();
    let [seeds, draws, repeat] = args.as_slice() else {
        panic!("expected seed count, draw count, and repeat count");
    };
    let seeds = seeds.parse().unwrap();
    let draws = draws.parse().unwrap();
    let repeat = repeat.parse().unwrap();
    assert!(seeds > 0 && draws > 0 && repeat > 0);

    println!("generator\tseed_ns\tdraw_ns\tseed_checksum\tdraw_checksum");

    benchmark("splitmix64", |seed| {
        let mut rng = SplitMix64::seed_from_u64(seed.into());
        move || rng.next_u64()
    }, seeds, draws, repeat);
    benchmark("mt19937", |seed| {
        // Every benchmark seed fits in one word of CPython's seed array.
        let mut rng = Mt::new_with_key([seed]);
        move || u64::from(rng.next_u32()) | (u64::from(rng.next_u32()) << 32)
    }, seeds, draws, repeat);
    benchmark("pcg32", |seed| {
        let mut rng = Pcg32::new(seed.into(), 0);
        move || rng.next_u64()
    }, seeds, draws, repeat);
    benchmark("xorshift32", |seed| {
        // Marsaglia's 13, 17, 5 recurrence using native u32 shifts.
        let mut word = seed;
        let mut next_word = move || {
            word ^= word << 13;
            word ^= word >> 17;
            word ^= word << 5;
            word
        };
        move || u64::from(next_word()) | (u64::from(next_word()) << 32)
    }, seeds, draws, repeat);
    benchmark("xoshiro256pp", |seed| {
        let mut rng = Xoshiro256PlusPlus::seed_from_u64(seed.into());
        move || rng.next_u64()
    }, seeds, draws, repeat);
    benchmark("philox4x32_10", |seed| {
        let mut rng = Philox::new([seed, 0], 0);
        move || rng.next_u64()
    }, seeds, draws, repeat);
    benchmark("chacha12", |seed| {
        let mut key = [0; 32];
        key[..4].copy_from_slice(&seed.to_le_bytes());
        let mut rng = ChaCha12Rng::from_seed(key);
        move || rng.next_u64()
    }, seeds, draws, repeat);
}
