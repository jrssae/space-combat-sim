// M9-T04: the kernels' transcendental maths give the bits recorded on Linux, so a build on any platform (the Windows DLL
// included) can prove it runs the same maths without Godot. Seeded inputs per function, plus the constants the kernels pass,
// hashed over the result bits. A changed hash means the maths moved: the parity recordings would move with it.

use std::f64::consts::PI;

// FNV-1a over 64-bit words, as the native digests hash.
struct Fnv(u64);

impl Fnv {
    fn new() -> Self {
        Fnv(0xcbf2_9ce4_8422_2325)
    }

    // NaN's payload is the hardware's, not the maths', so every NaN hashes alike.
    fn value(&mut self, x: f64) {
        self.word(if x.is_nan() { 0x7ff8_0000_0000_0000 } else { x.to_bits() });
    }

    fn word(&mut self, bits: u64) {
        for byte in bits.to_le_bytes() {
            self.0 ^= u64::from(byte);
            self.0 = self.0.wrapping_mul(0x0000_0100_0000_01b3);
        }
    }
}

// A seeded stream of inputs, the same on every platform.
struct SplitMix(u64);

impl SplitMix {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9e37_79b9_7f4a_7c15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
        z ^ (z >> 31)
    }

    // Uniform in [lo, hi).
    fn range(&mut self, lo: f64, hi: f64) -> f64 {
        lo + (hi - lo) * ((self.next() >> 11) as f64 / (1u64 << 53) as f64)
    }
}

const SAMPLES: usize = 1000;

// Values every function sees besides its seeded range: the edges where implementations part ways.
const EDGES: [f64; 12] = [0.0, -0.0, 1.0, -1.0, 0.5, PI, -PI, PI / 2.0, 1e-300, 1e-8, 1e8, 710.0];

// The arguments the kernels pass as constants (values copied, so a retuned constant does not move these hashes): the radar's
// tilt and range scale, the brains' cones in radians, the tier's gun gate, the sweep grid's cell levels.
const CONSTANTS: [f64; 9] = [
    0.35,
    25000.0 / 5000.0,
    15.0 * (PI / 180.0),
    (180.0 - 150.0) * (PI / 180.0),
    40.0 * (PI / 180.0),
    1.5 * PI / 180.0,
    4.0,
    25000.0,
    5000.0,
];

fn inputs(seed: u64, lo: f64, hi: f64) -> Vec<f64> {
    let mut rng = SplitMix(seed);
    let mut out: Vec<f64> = (0..SAMPLES).map(|_| rng.range(lo, hi)).collect();
    out.extend(EDGES);
    out.extend(CONSTANTS);
    out
}

fn unary(seed: u64, lo: f64, hi: f64, f: fn(f64) -> f64) -> u64 {
    let mut h = Fnv::new();
    for x in inputs(seed, lo, hi) {
        h.value(f(x));
    }
    h.0
}

fn binary(seed: u64, lo: f64, hi: f64, f: fn(f64, f64) -> f64) -> u64 {
    let mut h = Fnv::new();
    let xs = inputs(seed, lo, hi);
    let ys = inputs(seed ^ 0x5555, lo, hi);
    for (x, y) in xs.iter().zip(ys.iter()) {
        h.value(f(*x, *y));
    }
    h.0
}

fn unary_f32(seed: u64, lo: f64, hi: f64, f: fn(f32) -> f32) -> u64 {
    let mut h = Fnv::new();
    for x in inputs(seed, lo, hi) {
        h.value(f64::from(f(x as f32)));
    }
    h.0
}

fn binary_f32(seed: u64, lo: f64, hi: f64, f: fn(f32, f32) -> f32) -> u64 {
    let mut h = Fnv::new();
    let xs = inputs(seed, lo, hi);
    let ys = inputs(seed ^ 0x5555, lo, hi);
    for (x, y) in xs.iter().zip(ys.iter()) {
        h.value(f64::from(f(*x as f32, *y as f32)));
    }
    h.0
}

fn sincos_bits(x: f64) -> f64 {
    let (s, c) = libm::sincos(x);
    if s.is_nan() || c.is_nan() {
        return f64::NAN;
    }
    f64::from_bits(s.to_bits() ^ c.to_bits().rotate_left(1))
}

fn pow_levels(x: f64) -> f64 {
    libm::pow(4.0, (x.abs() * 4.0).floor())
}

// M9-T20: a capital's target score raises threat and value to its doctrine's weights (real exponents).
fn pow_real(seed: u64) -> u64 {
    let mut h = Fnv::new();
    let bases = inputs(seed, 0.01, 1e4);
    let weights = inputs(seed ^ 0x5555, 0.0, 3.0);
    for (x, y) in bases.iter().zip(weights.iter()) {
        h.value(libm::pow(*x, *y));
    }
    h.0
}

// M9-T20: the far fire's point-defence share is 0.79 raised to a toughness, and its Gaussian takes the log of a unit roll.
fn far_fire_values() -> u64 {
    let mut h = Fnv::new();
    for k in 1..=16 {
        h.value(libm::pow(0.79, f64::from(k)));
    }
    let mut rng = SplitMix(17);
    for _ in 0..SAMPLES {
        h.value(libm::log(rng.range(1e-12, 1.0)));
    }
    h.value(libm::log(1e-12));
    h.0
}

// M9-T20: data gives cones and arcs in degrees (beam arcs, mine cones, brain mounts), so the half and whole degrees are pinned.
fn degree_cosines() -> u64 {
    let mut h = Fnv::new();
    for k in 0..=360 {
        h.value(libm::cos((f64::from(k) * 0.5).to_radians()));
    }
    h.0
}

// Every function the kernels call, with its seed, input range and the hash recorded on Linux (the last three: M9-T20).
fn table() -> Vec<(&'static str, u64, u64)> {
    vec![
        ("sin", unary(1, -10.0, 10.0, libm::sin), 0x3691_b2e7_0d9e_d84d),
        ("cos", unary(2, -10.0, 10.0, libm::cos), 0xee86_0379_3710_a04b),
        ("tan", unary(3, -1.6, 1.6, libm::tan), 0x534d_15ad_b607_bddb),
        ("asin", unary(4, -1.0, 1.0, libm::asin), 0xe58f_393e_2d4c_de44),
        ("acos", unary(5, -1.0, 1.0, libm::acos), 0x04a6_ce3f_882a_c0ee),
        ("atan", unary(6, -50.0, 50.0, libm::atan), 0x7a2f_ef0b_9ccc_a0a0),
        ("exp", unary(7, -20.0, 5.0, libm::exp), 0x6b47_9228_7f8d_a9d4),
        ("log", unary(8, 1e-3, 1e5, libm::log), 0x156f_150d_eb16_2d9f),
        ("sincos", unary(9, -10.0, 10.0, sincos_bits), 0x9725_8d36_00e8_dad1),
        ("pow", unary(10, 0.0, 4.0, pow_levels), 0xa28a_4b9e_5ab5_5f1e),
        ("atan2", binary(11, -100.0, 100.0, libm::atan2), 0xbb22_d829_6df4_982f),
        ("hypot", binary(12, -1e4, 1e4, libm::hypot), 0x2569_2e7d_e375_9962),
        ("sinf", unary_f32(13, -10.0, 10.0, libm::sinf), 0x012b_13a7_c4af_c0dc),
        ("cosf", unary_f32(14, -10.0, 10.0, libm::cosf), 0xbe6a_60a8_07c6_ceaf),
        ("atan2f", binary_f32(15, -100.0, 100.0, libm::atan2f), 0xe27f_5f9e_39c4_4063),
        ("pow_real", pow_real(16), 0xbc62_b0f7_e8ad_97dd),
        ("far_fire", far_fire_values(), 0x35ba_b872_8e49_f592),
        ("degree_cosines", degree_cosines(), 0x7098_5335_4f7a_67b3),
    ]
}

#[test]
fn maths_golden() {
    let mut moved = Vec::new();
    for (name, got, recorded) in table() {
        if got != recorded {
            moved.push(format!("{name}: 0x{got:016x} (recorded 0x{recorded:016x})"));
        }
    }
    assert!(moved.is_empty(), "the kernels' maths moved:\n{}", moved.join("\n"));
}
