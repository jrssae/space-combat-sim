//! Capitals keep apart: whatever course a captain picks for its fight, it does not close on another capital faster than it
//! could still stop short of it, and it opens a gap that is too small.
//!
//! - **Why.** Every captain of a side flies straight at the same target and holds the same range from it, so ships abreast come
//!   together as they close in, and long hulls side by side sweep through each other as they turn onto their attitude.
//! - **The gap.** Each hull is a round bar along its keel (`clear_shot::Bar`). The gap is the least between the two bars as they lie,
//!   half way round to the headings their helms hold, and there.
//! - **The rule.** Along the line between the two nearest points a ship may close no faster than its thrust along that line stops it in
//!   with `apart_m` to spare; nearer than that it opens, at most `OPEN_MPS`. The rest of its course stays. A turn that would sweep
//!   into the other hull waits until there is room for it; of two, the one that joined first turns first.
//!   Closing too fast already on one beside its way, its bow comes round to point past that one, so its mains do not push it on. One
//!   straight ahead there is no pointing past: its retros stop it.
//! - **Who.** Every capital with a brain, friend or foe; not on orders, nor on its way into a point or a gate. Stations, wrecks and rocks
//!   are bent round after this (`stations`, `rocks`), and their detour, when there is one, is what is flown.
//!
//! Engine-free (the guard in test_sim_core reads this file): plain rows and numbers in, plain numbers out. No randomness.
use godot::builtin::Vector3;

use super::attitude::{nose, unit_or};
use super::clear_shot::{Bar, bar_of};
use super::{CapitalJob, Course, EXIT_AHEAD, EXIT_FOUND, STATE_WITHDRAW};
use crate::rows::Rows;
use crate::v3::{UP, add, clampf, dot, length, length_squared, maxf, minf, normalized, scale, sub};

/// Hulls further apart than this are not looked at, m: ships that converge from both sides are fast long before they are near.
const NEAR_M: f64 = 10000.0;
/// The share of its thrust a stop is planned with.
const BRAKE_SHARE: f64 = 0.5;
/// A gap too small is opened over this long, s, at most this fast, m/s.
const OPEN_S: f64 = 20.0;
const OPEN_MPS: f64 = 8.0;
/// A turn that would leave less than this between the hulls waits, m.
const TURN_ROOM_M: f64 = 30.0;
/// Another that lies this near straight ahead (cosine) is braked for, not pointed past.
const AHEAD_COS: f32 = 0.7;
/// How often the neighbors' rooms are weighed against each other.
const PASSES: usize = 3;

/// `course` of capital `k` on row `r`, kept off the other capitals.
pub fn keep<F: Fn(i64) -> i64>(job: &CapitalJob, k: usize, rows: &Rows, row_of: &F, r: usize, state: u8, course: Course) -> Course {
    let room_m = job.tuning.apart_m;
    if room_m <= 0.0 || (state == STATE_WITHDRAW && matches!(job.entries[k].status.exit, EXIT_FOUND | EXIT_AHEAD)) {
        return course;
    }
    let e = &job.entries[k];
    let cap = &e.spec.helm.cap;
    let side = minf(cap.a_rcs_x, cap.a_rcs_y);
    let bow = nose(&rows.bases[r]);
    let then = unit_or(course.heading, bow);
    let mut out = course;
    let mut own: Option<Bar> = None;
    let mut kept: Vec<Near> = Vec::new();
    for (n, o) in job.entries.iter().enumerate() {
        let Ok(j) = usize::try_from(row_of(o.spec.body)) else { continue };
        if n == k || j >= rows.positions.len() {
            continue;
        }
        let off = sub(rows.positions[r], rows.positions[j]);
        if f64::from(length(off)) > NEAR_M + rows.radii[r] + rows.radii[j] {
            continue;
        }
        let a = own.get_or_insert_with(|| bar_of(rows, r));
        let b = bar_of(rows, j);
        let its_bow = nose(&rows.bases[j]);
        // Two that would turn at once: the one that joined later leaves the other room for any turn.
        let its_then = if e.ordinal > o.ordinal { unit_or(off, its_bow) } else { unit_or(o.helm.heading, its_bow) };
        let halves = a.half + b.half;
        let mut least = (f64::INFINITY, UP);
        for (mine, its) in poses(bow, then, its_bow, its_then) {
            let (gap, way) = between_bars(off, a, mine, &b, its);
            if gap - halves < least.0 {
                least = (gap - halves, way);
            }
        }
        let (gap, way) = least;
        // What it can brake with along that line as it lies: its engines when the other is ahead or astern, else its side thrusters.
        let along = f64::from(dot(way, bow));
        let lengthwise = if along < 0.0 { cap.a_retro } else { cap.a_main };
        let aside = (1.0 - along * along).max(0.0).sqrt();
        let brake = BRAKE_SHARE / maxf(along.abs() / maxf(lengthwise, 1e-6), aside / maxf(side, 1e-6));
        let least_mps = if gap > room_m { -(2.0 * brake * (gap - room_m)).sqrt() } else { minf((room_m - gap) / OPEN_S, OPEN_MPS) };
        kept.push(Near { off, bar: b, its_bow, its_then, way, least_mps, its: rows.velocities[j] });
    }
    let Some(own) = own else { return out };
    if !turns_clear(&own, &kept, bow, then) {
        (out.heading, out.up) = (bow, Vector3::ZERO);
    }
    // One neighbor's room may push it at the next, so they are weighed together, a few times over.
    for _ in 0..PASSES {
        for &Near { way, least_mps, its, .. } in &kept {
            let opening = f64::from(dot(sub(out.velocity, add(its, job.rest)), way));
            if opening < least_mps {
                out.velocity = add(out.velocity, scale(way, (least_mps - opening) as f32));
            }
        }
    }
    // Too fast already: its mains push harder than its side thrusters hold it off, so its bow comes round to point past the other.
    for &Near { way, least_mps, its, .. } in &kept {
        let toward = dot(out.heading, way);
        if f64::from(dot(sub(rows.velocities[r], its), way)) < least_mps && toward < 0.0 && toward > -AHEAD_COS && !e.spec.helm.gravitic {
            let past = unit_or(sub(out.heading, scale(way, toward)), out.heading);
            if turns_clear(&own, &kept, bow, past) {
                (out.heading, out.up) = (past, Vector3::ZERO);
            }
        }
    }
    out
}

// Another capital near it: where it is from there, its hull, its bow now and once it has turned; the way from it at the least gap, how
// fast that gap must open at least (closing: below 0), and its velocity.
struct Near {
    off: Vector3,
    bar: Bar,
    its_bow: Vector3,
    its_then: Vector3,
    way: Vector3,
    least_mps: f64,
    its: Vector3,
}

// Two bows as they lie, half way round to where they turn, and there.
fn poses(bow: Vector3, then: Vector3, its_bow: Vector3, its_then: Vector3) -> [(Vector3, Vector3); 3] {
    [(bow, its_bow), (unit_or(add(bow, then), then), unit_or(add(its_bow, its_then), its_then)), (then, its_then)]
}

// Whether the hull `own` may turn from `bow` to `then` beside all of `kept`: no turn brings two hulls nearer than they are and too near.
fn turns_clear(own: &Bar, kept: &[Near], bow: Vector3, then: Vector3) -> bool {
    kept.iter().all(|n| {
        let gaps = poses(bow, then, n.its_bow, n.its_then).map(|(mine, its)| between_bars(n.off, own, mine, &n.bar, its).0 - own.half - n.bar.half);
        gaps[1..].iter().all(|&gap| gap >= TURN_ROOM_M || gap >= gaps[0])
    })
}

// How far apart the keels of two bars are, the first lying along `bow` at `off` from the second along `its`, and the way from the
// second to the first there.
pub(super) fn between_bars(off: Vector3, a: &Bar, bow: Vector3, b: &Bar, its: Vector3) -> (f64, Vector3) {
    let (p1, q1) = (add(off, scale(bow, -a.astern as f32)), add(off, scale(bow, a.ahead as f32)));
    let (p2, q2) = (scale(its, -b.astern as f32), scale(its, b.ahead as f32));
    let (d1, d2, r) = (sub(q1, p1), sub(q2, p2), sub(p1, p2));
    let dd = |a: Vector3, b: Vector3| f64::from(dot(a, b));
    let (aa, ee) = (maxf(f64::from(length_squared(d1)), 1e-6), maxf(f64::from(length_squared(d2)), 1e-6));
    let (f, c, bb) = (dd(d2, r), dd(d1, r), dd(d1, d2));
    let denom = aa * ee - bb * bb;
    let s = if denom > 1e-6 * aa * ee { clampf((bb * f - c * ee) / denom, 0.0, 1.0) } else { 0.5 };
    let t = clampf((bb * s + f) / ee, 0.0, 1.0);
    let s = clampf((bb * t - c) / aa, 0.0, 1.0);
    let way = sub(add(p1, scale(d1, s as f32)), add(p2, scale(d2, t as f32)));
    let d = f64::from(length(way));
    if d > 1.0 {
        return (d, normalized(way));
    }
    (0.0, unit_or(off, UP))
}

#[cfg(test)]
mod tests;
