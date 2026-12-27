// The attitude a capital fights in (D12.10): the way its own hull should face the target so the most mount dps bears on
// it, broadside for a turret ship, bow-on for fixed bow guns, belly-on where the guns sit below. A mount bears along a
// direction when that direction lies inside its cone and its own hull does not stand in the way (worked out once against
// the hull's own volumes).
use godot::builtin::{Basis, Vector3};

use crate::capital_helm::trails_by;
use crate::rows::{Rows, Surface};
use crate::station_target::is_station;
use crate::surface;
use crate::v3::{add, cross, dot, length, neg, normalized, rotated, scale, sub, xform};

use super::{BrainMount, CapitalSpec, MOUNT_HINGED, Memory, ROLE_PD, Tuning};

const S2: f32 = std::f32::consts::FRAC_1_SQRT_2;
const S3: f32 = 0.577_350_26;

/// The attitudes weighed, in the ship's own frame: the target dead ahead first, then abeam, below, above, astern, then the
/// twelve edges and eight corners between them. Ties go to the earlier one.
pub const DIRECTIONS: [Vector3; 26] = [
    Vector3::new(0.0, 0.0, -1.0),
    Vector3::new(1.0, 0.0, 0.0),
    Vector3::new(-1.0, 0.0, 0.0),
    Vector3::new(0.0, -1.0, 0.0),
    Vector3::new(0.0, 1.0, 0.0),
    Vector3::new(0.0, 0.0, 1.0),
    Vector3::new(S2, 0.0, -S2),
    Vector3::new(-S2, 0.0, -S2),
    Vector3::new(0.0, -S2, -S2),
    Vector3::new(0.0, S2, -S2),
    Vector3::new(S2, -S2, 0.0),
    Vector3::new(-S2, -S2, 0.0),
    Vector3::new(S2, S2, 0.0),
    Vector3::new(-S2, S2, 0.0),
    Vector3::new(S2, 0.0, S2),
    Vector3::new(-S2, 0.0, S2),
    Vector3::new(0.0, -S2, S2),
    Vector3::new(0.0, S2, S2),
    Vector3::new(S3, S3, -S3),
    Vector3::new(-S3, S3, -S3),
    Vector3::new(S3, -S3, -S3),
    Vector3::new(-S3, -S3, -S3),
    Vector3::new(S3, S3, S3),
    Vector3::new(-S3, S3, S3),
    Vector3::new(S3, -S3, S3),
    Vector3::new(-S3, -S3, S3),
];

// How far out a mount's line along a direction is tested against its own hull, m, and how far off its base it starts.
const LINE_M: f32 = 2000.0;
const LIFT_M: f32 = 2.0;
// A mount's weight on a target out of its reach: it still bears once the range closes.
const OUT_OF_REACH: f64 = 0.25;
// A mount is locked ahead when its cone has no width and its axis is the bow's, within half a degree (cosine).
const LOCKED_COS: f32 = 0.999_96;
// The furthest a bow-on hull leads its target, rad (30 degrees): one that swings round faster is not followed anyway.
const LEAD_MAX_RAD: f64 = 0.52;
// The most the bow is pitched to lay a locked line on a target (the sine of 30 degrees): nearer than that it is alongside.
const PITCH_MAX_SIN: f64 = 0.5;
// A locked line within this of the ship's middle, m, is left to the bow: the part it is laid on is at least this thick either way
// (half of `aim::BULKY_M`).
const NEAR_MIDDLE_M: f64 = 10.0;
// Weapons that do at least this share of the strongest one's damage count as its equals (the numbers come rounded).
const EQUAL_SHARE: f64 = 0.999;

/// Each mount's bearings, one bit per `DIRECTIONS` entry: inside its cone and, with the hull's own volumes, clear of them.
pub fn bearings(spec: &CapitalSpec, own: Option<&Surface>) -> Vec<u32> {
    spec.mounts
        .iter()
        .map(|m| {
            let mut bits = 0u32;
            let from = add(m.at, scale(m.axis, LIFT_M));
            for (k, d) in DIRECTIONS.iter().enumerate() {
                if dot(*d, m.axis) < m.cos_half {
                    continue;
                }
                let blocked = own.is_some_and(|s| {
                    let to = add(from, scale(*d, LINE_M));
                    surface::enters_from_outside(s, wide(from), wide(to))
                });
                if !blocked {
                    bits |= 1 << k;
                }
            }
            bits
        })
        .collect()
}

/// The attitude toward a target `to_target` away (World), as an index of `DIRECTIONS`, and the heading and top that bring
/// the ship's hull round to it from `basis` by the shortest turn; with the bow to it, the bow goes to `bow_to` (`bow_to`). The held
/// attitude stays unless another brings `margin` more.
pub fn choose(
    spec: &CapitalSpec,
    memory: &Memory,
    basis: &Basis,
    to_target: Vector3,
    bow_to: Vector3,
    held: u8,
    t: &Tuning,
) -> (u8, Vector3, Vector3) {
    let range_m = f64::from(length(to_target));
    let mut scores = [0.0f64; DIRECTIONS.len()];
    for (i, m) in spec.mounts.iter().enumerate() {
        if !m.fights() {
            continue;
        }
        let bits = memory.bearings.get(i).copied().unwrap_or_else(|| cone_bits(m.axis, m.cos_half));
        let weight = m.dps * if m.range_m >= range_m { 1.0 } else { OUT_OF_REACH };
        for (k, s) in scores.iter_mut().enumerate() {
            if bits & (1 << k) != 0 {
                *s += weight;
            }
        }
    }
    let top = scores.iter().copied().fold(0.0, f64::max);
    let held = usize::from(held).min(DIRECTIONS.len() - 1);
    // Of the attitudes that bring nearly the most to bear (a flank and its mirror), the one the hull turns to soonest; the
    // held one while it is still among them.
    let want = unit_or(to_target, nose(basis));
    let mut best = held;
    if scores[held] * t.attitude_margin < top || top <= 0.0 {
        let mut least = f32::INFINITY;
        for (k, &score) in scores.iter().enumerate() {
            if score * t.attitude_margin < top {
                continue;
            }
            let turn = 1.0 - dot(normalized(xform(basis, DIRECTIONS[k])), want);
            if turn < least {
                least = turn;
                best = k;
            }
        }
    }
    let (heading, up) = match locked_height(spec).filter(|_| best == 0) {
        Some(height) => (over(basis, bow_to, height), Vector3::ZERO),
        None => heading_for(basis, DIRECTIONS[best], if best == 0 { bow_to } else { to_target }),
    };
    // Bow-on and stern-on attitudes leave the roll alone: every top serves.
    let up = if best == 0 || best == 5 { Vector3::ZERO } else { up };
    (best as u8, heading, up)
}

/// Whether a weapon locked dead ahead still works: only the helm aims it.
pub fn locks_ahead(spec: &CapitalSpec) -> bool {
    locked(spec).next().is_some()
}

/// The way (World, its length the range) from the ship at row `r` to where its bow belongs in a fight with row `j`: to `at` (that
/// row's frame), solid hull, while a weapon locked ahead works, else to the target's middle.
pub fn bow_to(spec: &CapitalSpec, rows: &Rows, r: usize, j: usize, at: Option<Vector3>) -> Vector3 {
    let at = match at.filter(|_| locks_ahead(spec) || is_station(rows, j)) {
        Some(local) => add(rows.positions[j], xform(&rows.bases[j], local)),
        None => rows.positions[j],
    };
    sub(at, rows.positions[r])
}

/// Whether the ship fights bow-on: its hull asks for it, and a weapon locked dead ahead (a cone of no width about the bow)
/// still works. With the last of those gone it picks its attitude as any other hull (`choose`). A hull built without one (all
/// its guns turn) asks for the bow itself, and keeps it on its target while any weapon works.
pub fn bow_on(spec: &CapitalSpec) -> bool {
    spec.bow_on
        && (locks_ahead(spec) || !spec.mounts.iter().any(locked_ahead) && spec.mounts.iter().any(BrainMount::fights))
}

// Its working weapons locked dead ahead.
fn locked(spec: &CapitalSpec) -> impl Iterator<Item = &BrainMount> {
    spec.mounts.iter().filter(|m| m.fights() && locked_ahead(m))
}

// Whether mount `m` is a weapon locked dead ahead, working or not.
fn locked_ahead(m: &BrainMount) -> bool {
    m.role != ROLE_PD && m.cos_half >= LOCKED_COS && m.axis.z < -LOCKED_COS
}

/// How high over the ship's middle the line of its strongest weapon locked ahead runs, m (equals: their middle), when the bow
/// must be aimed for it: none without any, or when it lies so near the middle that the bow does as well. Guns on a hinge, and those
/// whose shots cross at a point, find its height by themselves and are left out.
pub fn locked_height(spec: &CapitalSpec) -> Option<f64> {
    let guns = || locked(spec).filter(|m| m.kind != MOUNT_HINGED);
    let most = guns().map(|m| m.dps).fold(0.0, f64::max);
    let (sum, n) = guns().filter(|m| m.dps >= most * EQUAL_SHARE).fold((0.0, 0.0), |(s, n), m| (s + f64::from(m.at.y), n + 1.0));
    (n > 0.0).then(|| sum / n).filter(|h| h.abs() > NEAR_MIDDLE_M)
}

/// The bow's heading that lays a line running `height` m over the ship's middle, not the bow's own, on the target: pitched up
/// for guns that hang below, more the nearer it is. The turn is about the ship's own beam, as it lies now.
pub fn over(basis: &Basis, to_target: Vector3, height: f64) -> Vector3 {
    let way = unit_or(to_target, nose(basis));
    let top = xform(basis, Vector3::new(0.0, 1.0, 0.0));
    let beam = cross(way, top);
    let range = f64::from(length(to_target));
    if length(beam) < 1e-3 || range < 1.0 {
        return way;
    }
    let pitch = libm::asin((-height / range).clamp(-PITCH_MAX_SIN, PITCH_MAX_SIN));
    rotated(way, normalized(beam), pitch as f32)
}

/// The bow-on attitude as `choose` gives it, held on a target moving at `velocity` against the ship: the bow at the target,
/// (its locked weapons' line, `over`) led by what the helm trails as the target swings round, the roll left alone.
pub fn ahead(spec: &CapitalSpec, basis: &Basis, to_target: Vector3, velocity: Vector3) -> (u8, Vector3, Vector3) {
    let way = match locked_height(spec) {
        Some(height) => over(basis, to_target, height),
        None => unit_or(to_target, nose(basis)),
    };
    let swing = cross(way, scale(velocity, 1.0 / length(to_target).max(1.0)));
    let rate = length(swing);
    if rate < 1e-6 {
        return (0, way, Vector3::ZERO);
    }
    let lead = trails_by(&spec.helm, f64::from(rate)).min(LEAD_MAX_RAD);
    (0, rotated(way, scale(swing, 1.0 / rate), lead as f32), Vector3::ZERO)
}

/// The heading (the bow's World direction) and top that turn the ship's own `local` axis onto `to_target` by the shortest
/// turn of the whole hull.
pub fn heading_for(basis: &Basis, local: Vector3, to_target: Vector3) -> (Vector3, Vector3) {
    let nose = nose(basis);
    let top = normalized(xform(basis, Vector3::new(0.0, 1.0, 0.0)));
    let want = unit_or(to_target, nose);
    let have = normalized(xform(basis, local));
    let axis = cross(have, want);
    let sin = length(axis);
    let cos = dot(have, want);
    if sin < 1e-6 {
        if cos > 0.0 {
            return (nose, top);
        }
        // Exactly the wrong way: half a turn about the ship's own up.
        return (rotated(nose, top, std::f32::consts::PI), top);
    }
    let (axis, angle) = (scale(axis, 1.0 / sin), libm::atan2f(sin, cos));
    (rotated(nose, axis, angle), rotated(top, axis, angle))
}

/// The bow's World direction.
pub fn nose(basis: &Basis) -> Vector3 {
    neg(Vector3::new(basis.rows[0].z, basis.rows[1].z, basis.rows[2].z))
}

/// `v` as a unit vector, or `fallback` when it is too short to have a direction.
pub fn unit_or(v: Vector3, fallback: Vector3) -> Vector3 {
    if length(v) > 1e-6 { normalized(v) } else { fallback }
}

// The bits of every direction inside a cone, for a mount whose hull lines are not worked out yet.
fn cone_bits(axis: Vector3, cos_half: f32) -> u32 {
    let mut bits = 0u32;
    for (k, d) in DIRECTIONS.iter().enumerate() {
        if dot(*d, axis) >= cos_half {
            bits |= 1 << k;
        }
    }
    bits
}

fn wide(v: Vector3) -> [f64; 3] {
    [f64::from(v.x), f64::from(v.y), f64::from(v.z)]
}
