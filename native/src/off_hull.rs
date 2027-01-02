//! A carrier's warships keep off its hull: seven kilometers that swing round sweep what is beside them faster than a warship gets away.
//!
//! - **The sweep.** The hull can turn to lie anywhere inside the ball about its middle that holds it. Outside that ball it can only
//!   come nearer by flying there, which a warship sees and outruns.
//! - **On their own** (`keep_out`) they stay outside the ball: their way goes round it, and inside it they leave, straight out from
//!   the side of the hull they are on.
//! - **In the racks' hands** (`guard`) they fly inside it, below the recesses and on the flanks, where the hull moves slowly. Their way is looked
//!   ahead with the carrier's turning in it, and where it would bring them to the hull another is taken.
//!
//! Engine-free (the guard in test_sim_core reads this file): plain numbers in and out, the same on any thread.
use godot::builtin::{Basis, Vector3};

use crate::v3::{add, col_a, col_b, col_c, cross, dot, length, neg, normalized, rotated, scale, sub, xform, xform_inv};

/// The way ahead is looked at this far, s, in steps of this, s.
const LOOK_S: f32 = 16.0;
const STEP_S: f32 = 1.0;
/// A hull's middle keeps this far from the carrier's box, m, when there is a choice: half of its own length and room to spare.
pub const ROOM_M: f32 = 180.0;
/// How fast one in danger flies, and one that leaves the ball, against the carrier, m/s.
const ESCAPE_MPS: f32 = 260.0;
const LEAVE_MPS: f32 = 200.0;
/// The share of its push a stop before the ball is planned with.
const STOP_SHARE: f32 = 0.5;
/// How far outside the ball a way that leads through it is bent, m: as far as it goes in this time, s, as it needs to stop, and this at least.
const BEND_S: f32 = 8.0;
const BEND_M: f32 = 1500.0;
/// Another way is taken only when it keeps this much farther off, m: two alike would be flown by turns.
const BETTER_M: f32 = 5.0;

/// The carrier's hull: the middle of its box in the carrier's frame (a hull may reach much farther aft of its origin than ahead), half the box,
/// and the radius of the ball about its origin that it can sweep.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Hull {
    pub middle: Vector3,
    pub half: Vector3,
    pub sweep_m: f32,
}

impl Hull {
    pub fn new(middle: Vector3, half: Vector3) -> Hull {
        Hull { middle, half, sweep_m: length(add(middle.abs(), half)) }
    }

    /// How far its box reaches from the carrier's origin along `way` (the carrier's frame, unit), m.
    pub fn reach_m(&self, way: Vector3) -> f32 {
        dot(self.middle, way) + dot(self.half, way.abs())
    }
}

/// How the carrier flies, World frame: `gain` is what its spin gains, rad/s2, and `most` the fastest it turns, rad/s.
#[derive(Clone, Copy, Debug)]
pub struct Motion {
    pub at: Vector3,
    pub basis: Basis,
    pub velocity: Vector3,
    pub spin: Vector3,
    pub gain: Vector3,
    pub most: f32,
}

/// How far `p` (the carrier's frame) lies outside the hull's box, m; below 0 inside it.
pub fn gap(hull: &Hull, p: Vector3) -> f32 {
    let p = sub(p, hull.middle);
    let d = Vector3::new(p.x.abs() - hull.half.x, p.y.abs() - hull.half.y, p.z.abs() - hull.half.z);
    let out = Vector3::new(d.x.max(0.0), d.y.max(0.0), d.z.max(0.0));
    length(out) + d.x.max(d.y).max(d.z).min(0.0)
}

/// The least gap over the time looked ahead for a ship at `p` moving with `v` that pushes `push` m/s2 until it holds `wanted` (World). With a
/// `place` (the carrier's frame) it flies there, no faster than that, and stops.
pub fn least_gap(hull: &Hull, m: &Motion, p: Vector3, v: Vector3, wanted: Vector3, push: f32, place: Option<Vector3>) -> f32 {
    let mut r = sub(p, m.at);
    let mut u = sub(v, m.velocity);
    let mut goal = sub(wanted, m.velocity);
    let speed = length(goal);
    let mut spin = m.spin;
    let mut basis = m.basis;
    let mut least = gap(hull, xform_inv(&basis, r));
    for _ in 0..(LOOK_S / STEP_S) as usize {
        if let Some(place) = place {
            let way = sub(xform(&basis, place), r);
            let far = length(way);
            goal = scale(way, speed.min((2.0 * STOP_SHARE * push * far).sqrt()).min(far / STEP_S) / far.max(1e-3));
        }
        let change = sub(goal, u);
        let most = push * STEP_S;
        let far = length(change);
        let next = if far <= most { goal } else { add(u, scale(change, most / far)) };
        r = add(r, scale(add(u, next), 0.5 * STEP_S));
        u = next;
        let faster = add(spin, scale(m.gain, STEP_S));
        // It gains on until it turns as fast as it can; one that slows down is not trusted to.
        if length(faster) <= m.most.max(length(spin)) && dot(faster, faster) > dot(spin, spin) {
            spin = faster;
        }
        let rate = length(spin);
        if rate > 1e-6 {
            let axis = scale(spin, 1.0 / rate);
            let turn = |a: Vector3| rotated(a, axis, rate * STEP_S);
            basis = Basis::from_cols(turn(col_a(&basis)), turn(col_b(&basis)), turn(col_c(&basis)));
        }
        least = least.min(gap(hull, xform_inv(&basis, r)));
    }
    least
}

// The way straight out from the side of the hull `p` (the carrier's frame) is on.
fn way_out(hull: &Hull, p: Vector3) -> Vector3 {
    let p = sub(p, hull.middle);
    if p.z.abs() > hull.half.z {
        return normalized(p);
    }
    let (x, y) = (p.x / hull.half.x.max(1.0), p.y / hull.half.y.max(1.0));
    if x * x + y * y < 1e-6 {
        return Vector3::new(0.0, -1.0, 0.0);
    }
    if x.abs() > y.abs() { Vector3::new(x.signum(), 0.0, 0.0) } else { Vector3::new(0.0, y.signum(), 0.0) }
}

/// `wanted`, or where that brings the ship to the hull the velocity that keeps it farthest off (World). `place`: where it is bound for (the
/// carrier's frame), if it stops there.
pub fn guard(hull: &Hull, m: &Motion, p: Vector3, v: Vector3, wanted: Vector3, push: f32, place: Option<Vector3>) -> Vector3 {
    let r = sub(p, m.at);
    let reach = length(sub(v, m.velocity)).max(length(sub(wanted, m.velocity))) * LOOK_S;
    if length(r) > hull.sweep_m + ROOM_M + reach {
        return wanted;
    }
    let mut best = (least_gap(hull, m, p, v, wanted, push, place), wanted);
    // A place that lies nearer than that is no danger by itself.
    let room = place.map_or(ROOM_M, |at| ROOM_M.min(gap(hull, at) - BETTER_M));
    if best.0 >= room {
        return wanted;
    }
    let local = xform_inv(&m.basis, r);
    let out = xform(&m.basis, way_out(hull, local));
    let round = cross(m.spin, r);
    let with_it = if length(round) > 1.0 { normalized(round) } else { Vector3::ZERO };
    let (x, y, z) = (col_a(&m.basis), col_b(&m.basis), col_c(&m.basis));
    let ways = [
        out,
        add(out, with_it),
        with_it,
        normalized(r),
        add(normalized(r), with_it),
        x,
        neg(x),
        y,
        neg(y),
        z,
        neg(z),
        add(out, x),
        sub(out, x),
        add(out, z),
        sub(out, z),
    ];
    for way in ways {
        if length(way) < 1e-3 {
            continue;
        }
        let velocity = add(m.velocity, scale(normalized(way), ESCAPE_MPS));
        let least = least_gap(hull, m, p, v, velocity, push, None);
        if least > best.0 + BETTER_M {
            best = (least, velocity);
        }
    }
    best.1
}

/// The velocity of a ship on its own at `p`, moving with `v` and told to hold `wanted` (World), that keeps it out of the ball the hull can
/// sweep; none when its way does. `goal`: the place it is bound for, if it has one. `tie` picks a side when its way leads through the middle.
#[allow(clippy::too_many_arguments)]
pub fn keep_out(hull: &Hull, m: &Motion, p: Vector3, v: Vector3, wanted: Vector3, push: f32, goal: Option<Vector3>, tie: u32) -> Option<Vector3> {
    let r = sub(p, m.at);
    let d = length(r);
    let ball = hull.sweep_m + ROOM_M;
    if d < ball {
        let local = xform_inv(&m.basis, r);
        let straight = add(m.velocity, scale(xform(&m.basis, way_out(hull, local)), LEAVE_MPS));
        return Some(guard(hull, m, p, v, straight, push, None));
    }
    let n = scale(r, 1.0 / d);
    let own = sub(wanted, m.velocity);
    let speed = length(own);
    let inward = -dot(own, n);
    if inward <= 0.0 || speed < 1e-3 {
        return None;
    }
    let way = scale(own, 1.0 / speed);
    let nearest = d * inward / speed;
    let miss = length(add(r, scale(way, nearest)));
    let room = d - ball;
    let stop = inward * inward / (2.0 * STOP_SHARE * push);
    if miss >= ball || room > (speed * BEND_S).max(BEND_M).max(stop) {
        return None;
    }
    let most_in = (2.0 * STOP_SHARE * push * room).sqrt().min(inward);
    let goal_r = goal.map(|g| sub(g, m.at));
    if goal_r.is_some_and(|g| length(g) < ball) {
        // Bound for a place inside: it waits outside of it, above it.
        let over = add(own, scale(n, inward));
        return Some(add(m.velocity, sub(over, scale(n, most_in))));
    }
    let mut aside = add(own, scale(n, inward));
    if length(aside) < 0.1 * speed {
        let across = cross(n, col_c(&m.basis));
        let across = if length(across) < 0.1 { col_a(&m.basis) } else { normalized(across) };
        aside = if tie & 1 == 0 { across } else { neg(across) };
    }
    Some(add(m.velocity, sub(scale(normalized(aside), speed), scale(n, most_in))))
}

#[cfg(test)]
mod tests;
