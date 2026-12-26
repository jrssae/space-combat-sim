//! A carrier that swings round: its wing's places turn faster than a fighter can fly, and its hull sweeps the space beside it.
//! Until the turn slows a fighter lets its place go, works out where the hull will be against where it could be itself, and
//! flies the way that keeps it farthest from the skin. The carrier's turn is never slowed for it.
use godot::builtin::Vector3;

use crate::surface;
use crate::v3::{add, col_a, col_b, col_c, cross, div_s, dot, length, rotated, scale, sub, xform_inv};

use super::Ship;
use super::tick::Tick;

#[derive(Default)]
pub(super) struct Sweep {
    /// The hull turns too fast for the fighter to keep its place.
    pub(super) on: bool,
    // The way it flies (`way_velocity`), and when it is looked at again.
    way: usize,
    next_s: f64,
    last_spin: Vector3,
    last_s: f64,
}

// The hull's turn as it goes on: about `axis`, at `rate` rad/s now, growing by `gain` rad/s2 up to `top`.
pub(super) struct Turn {
    pub(super) axis: Vector3,
    rate: f64,
    gain: f64,
    top: f64,
}

impl Turn {
    /// A turn at `spin` that stays as it is.
    pub(super) fn steady(spin: Vector3) -> Turn {
        Turn::seen(spin, spin, 0.0)
    }

    /// The turn at `spin` that was `last_spin` `since` s ago.
    pub(super) fn seen(spin: Vector3, last_spin: Vector3, since: f64) -> Turn {
        let grown = if since > 0.0 && since < 0.5 { div_s(sub(spin, last_spin), since as f32) } else { Vector3::ZERO };
        let rate = f64::from(length(spin));
        if rate < 1e-4 {
            return Turn { axis: Vector3::ZERO, rate: 0.0, gain: 0.0, top: 0.0 };
        }
        let axis = div_s(spin, rate as f32);
        let gain = f64::from(dot(grown, axis)).max(0.0);
        // A steady turn's noise is no growth.
        if gain < 0.05 {
            return Turn { axis, rate, gain: 0.0, top: rate };
        }
        Turn { axis, rate, gain, top: rate.max(FULL_RATE).max(rate + 0.5 * gain) }
    }

    pub(super) fn turns(&self) -> bool {
        self.rate > 0.0
    }

    // How far round it is `t` s from now, rad, and how fast it turns by then.
    pub(super) fn at(&self, t: f64) -> (f64, f64) {
        let grown_s = if self.gain > 0.0 { (self.top - self.rate) / self.gain } else { 0.0 };
        if t < grown_s {
            return ((self.rate + 0.5 * self.gain * t) * t, self.rate + self.gain * t);
        }
        ((self.rate + 0.5 * self.gain * grown_s) * grown_s + self.top * (t - grown_s), self.top)
    }
}

/// A ship's ways out are still against the hull, or full thrust to either side along any of its own axes: base 3, a digit an axis.
const STILL: usize = 0;
/// How far ahead the turn is followed, s: a hull at full rate comes about half round.
const AHEAD_S: f64 = 6.0;
/// The finest step of that, s.
const STEP_S: f64 = 0.08;
/// This far from the skin a way is clear, and farther counts for no more than this, m.
const CLEAR_M: f64 = 80.0;
const AMPLE_M: f64 = 140.0;
/// How fast it flies out along each axis at most, m/s.
const OUT_MPS: f64 = 100.0;
/// How often the way is looked at again, s.
const LOOK_S: f64 = 0.2;
/// The shares of its side thrusters a place's circle may take before a fighter lets it go, and before it takes it up again.
const LET_GO_SHARE: f64 = 0.5;
const TAKE_UP_SHARE: f64 = 0.25;
/// A turn that has just begun counts as what it will be this much later, s, and grows to a big hull's full rate, rad/s.
const FORESEEN_S: f64 = 1.0;
const FULL_RATE: f64 = 0.55;
/// Outside the hull's own reach by this much a fighter flies on to its place, m.
const BEYOND_M: f64 = 400.0;

impl Sweep {
    pub(super) fn reset(&mut self) {
        *self = Sweep::default();
    }

    /// The velocity that keeps the ship clear of the turning carrier in row `l`, or none while it can fly in its place at `slot`.
    pub(super) fn keep_clear(&mut self, tick: &Tick, ship: &Ship, l: usize, slot: Vector3) -> Option<Vector3> {
        let p = &tick.p;
        let hull_at = tick.rows.positions[l];
        let turn = self.turn_of(tick.rows.angular[l], p.now_s);
        let own = sub(p.position, hull_at);
        if f64::from(length(own)) > tick.rows.radii[l] + BEYOND_M {
            self.on = false;
            return None;
        }
        let off_axis = |arm: Vector3| f64::from(length(cross(turn.axis, arm)));
        // One bound for a place past the ends, where the hull does not reach, minds the turn there is, not each touch of the helm.
        let foreseen_s = if surface::past_the_ends(tick.rows, l, slot) { 0.0 } else { FORESEEN_S };
        let soon = turn.top.min(turn.rate + turn.gain * foreseen_s);
        let pull = soon * soon * off_axis(sub(slot, hull_at)).max(off_axis(own));
        let side = ship.capability.a_rcs_x.min(ship.capability.a_rcs_y);
        let was_on = self.on;
        self.on = pull > side * if was_on { TAKE_UP_SHARE } else { LET_GO_SHARE };
        if !self.on {
            return None;
        }
        if !was_on || p.now_s >= self.next_s {
            let kept = if was_on { self.way } else { STILL };
            self.way = Self::best_way(tick, ship, l, &turn, kept);
            // The wing does not look all in one tick.
            self.next_s = p.now_s + LOOK_S * (1.0 + 0.25 * (ship.tie_hash & 3) as f64);
        }
        let to = way_velocity(self.way);
        let b = &p.basis;
        let out = add(add(scale(col_a(b), to[0] as f32), scale(col_b(b), to[1] as f32)), scale(col_c(b), to[2] as f32));
        Some(add(tick.rows.velocities[l], out))
    }

    // The turn from the hull's `spin` now and at the last look.
    fn turn_of(&mut self, spin: Vector3, now_s: f64) -> Turn {
        let turn = Turn::seen(spin, self.last_spin, now_s - self.last_s);
        (self.last_spin, self.last_s) = (spin, now_s);
        turn
    }

    // Still if that stays clear, else the way it is on already (`kept`) while that does, else the one that leaves the most room; of
    // equals the first, which leads away from the hull along every axis.
    fn best_way(tick: &Tick, ship: &Ship, l: usize, turn: &Turn, kept: usize) -> usize {
        let pieces: Vec<usize> =
            tick.hulls.iter().map(|&r| r as usize).filter(|&j| tick.rows.is_part_of(j, tick.rows.body_ids[l])).collect();
        let room = |way: usize, beat: f64| Self::room(tick, ship, l, &pieces, turn, way, beat);
        for way in [STILL, kept] {
            if room(way, CLEAR_M - 1.0) >= CLEAR_M {
                return way;
            }
        }
        let away = xform_inv(&tick.p.basis, sub(tick.p.position, tick.rows.positions[l]));
        let sides = |out: f32| if out >= 0.0 { [1, 0, 2] } else { [2, 0, 1] };
        let (mut best, mut most) = (STILL, f64::NEG_INFINITY);
        for x in sides(away.x) {
            for y in sides(away.y) {
                for z in sides(away.z) {
                    let way = x + 3 * y + 9 * z;
                    let m = room(way, most).min(AMPLE_M);
                    if m > most {
                        (best, most) = (way, m);
                    }
                }
            }
        }
        best
    }

    // The least room between the ship on `way` and the turning hull's `pieces` in the time ahead, m, or `beat` once it is no more than
    // that. One that meets the hull has less than none, the sooner the less.
    fn room(tick: &Tick, ship: &Ship, l: usize, pieces: &[usize], turn: &Turn, way: usize, beat: f64) -> f64 {
        let p = &tick.p;
        let cap = &ship.capability;
        let hull_at = tick.rows.positions[l];
        let own = sub(p.position, hull_at);
        let v = xform_inv(&p.basis, sub(p.velocity, tick.rows.velocities[l]));
        let to = way_velocity(way);
        let along = |v: f32, to: f64, pushes: (f64, f64), t: f64| {
            let dv = to - f64::from(v);
            let a = if dv >= 0.0 { pushes.0 } else { -pushes.1 };
            let there_s = if dv == 0.0 { 0.0 } else { (dv / a).min(t) };
            f64::from(v) * t + a * there_s * (t - 0.5 * there_s)
        };
        let mut least = f64::INFINITY;
        let mut t = 0.0;
        while t <= AHEAD_S {
            let gone = Vector3::new(
                along(v.x, to[0], (cap.a_rcs_x, cap.a_rcs_x), t) as f32,
                along(v.y, to[1], (cap.a_rcs_y, cap.a_rcs_y), t) as f32,
                along(v.z, to[2], (cap.a_retro, cap.a_main), t) as f32,
            );
            let b = &p.basis;
            let at = add(own, add(add(scale(col_a(b), gone.x), scale(col_b(b), gone.y)), scale(col_c(b), gone.z)));
            // Where it is against the hull as that stands by then: turned back into the hull as it stands now.
            let (angle, rate) = turn.at(t);
            let seen = add(hull_at, if angle > 0.0 { rotated(at, turn.axis, -angle as f32) } else { at });
            let mut gap = f64::INFINITY;
            for &j in pieces {
                gap = surface::gap_to(tick.rows, j, seen, j != l, gap);
            }
            least = least.min(gap);
            if least <= ship.radius {
                return t - AHEAD_S - 1.0;
            }
            if least <= beat {
                return beat;
            }
            // Nothing comes nearer than `least` before the two have closed the rest of the gap.
            let closing = rate * f64::from(length(at)) + 2.0 * OUT_MPS;
            t += ((gap - least) / closing).max(STEP_S);
        }
        least
    }
}

// The velocity of `way` against the hull, along the ship's own axes, m/s.
fn way_velocity(way: usize) -> [f64; 3] {
    [way % 3, way / 3 % 3, way / 9].map(|side| [0.0, OUT_MPS, -OUT_MPS][side])
}
