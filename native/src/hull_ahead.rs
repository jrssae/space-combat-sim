//! A way through the next seconds followed against a big hull, or a piece of one, as that flies on and turns: how near it comes and
//! when the skin is met. Whoever flies the way gives where it is by then: a pilot looking for a way out (`brain_behaviours`), and a
//! dock that asks whether something lies across its lane (`dock_kernels`). Engine-free (test_sim_core reads this file).
use godot::builtin::Vector3;

use crate::rows::{FLAG_RIGID, FLAG_TIER, Rows};
use crate::surface;
use crate::v3::{add, div_s, dot, length, rotated, sub};

/// The finest step along a way, s.
pub const STEP_S: f64 = 0.08;
/// Farther off than twice this from the hull's bounds nobody asks for more than that it is far, m.
pub const CLEAR_M: f64 = 60.0;
/// A turn that has just begun grows to a big hull's full rate, rad/s.
const FULL_RATE: f64 = 0.55;

/// A hull's turn as it goes on: about `axis`, at `rate` rad/s now, growing by `gain` rad/s2 up to `top`.
pub struct Turn {
    pub axis: Vector3,
    pub rate: f64,
    pub gain: f64,
    pub top: f64,
}

impl Turn {
    /// A turn at `spin` that stays as it is.
    pub fn steady(spin: Vector3) -> Turn {
        Turn::seen(spin, spin, 0.0)
    }

    /// The turn at `spin` that was `last_spin` `since` s ago.
    pub fn seen(spin: Vector3, last_spin: Vector3, since: f64) -> Turn {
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

    /// Whether it turns at all.
    pub fn turns(&self) -> bool {
        self.rate > 0.0
    }

    /// How far round it is `t` s from now, rad, and how fast it turns by then.
    pub fn at(&self, t: f64) -> (f64, f64) {
        let grown_s = if self.gain > 0.0 { (self.top - self.rate) / self.gain } else { 0.0 };
        if t < grown_s {
            return ((self.rate + 0.5 * self.gain * t) * t, self.rate + self.gain * t);
        }
        ((self.rate + 0.5 * self.gain * grown_s) * grown_s + self.top * (t - grown_s), self.top)
    }
}

/// How fast row `j` moves in the World's own frame, whose rest moves at `rest` there: a body's row holds that speed already, any other's (a
/// station's) its own motion against the rest. With no `rest` (the brains' copy of the rows) it is `Rows::moves_at`.
pub fn moves_in_world(rows: &Rows, j: usize, rest: Vector3) -> Vector3 {
    let m = rows.mover(j);
    if rows.flags[m] & (FLAG_RIGID | FLAG_TIER) != 0 { rows.velocities[m] } else { add(rows.velocities[m], rest) }
}

/// A hull near enough to be met: its rows, its own and its pieces', and how it turns.
pub struct Hull<'a> {
    pub rows: &'a Rows,
    pub row: usize,
    pub pieces: Vec<usize>,
    pub velocity: Vector3,
    pub turn: Turn,
}

impl<'a> Hull<'a> {
    /// The hull of row `j` with the pieces that ride on it. `rest`: `moves_in_world`.
    pub fn whole(rows: &'a Rows, j: usize, turn: Turn, rest: Vector3) -> Hull<'a> {
        let carried = rows.carried.iter().filter(|e| e.1 as usize == j).map(|e| e.0 as usize);
        Hull { rows, row: j, pieces: std::iter::once(j).chain(carried).collect(), velocity: moves_in_world(rows, j, rest), turn }
    }

    /// The piece of a wreck in row `j`, whose speed there is against the World's `rest`.
    pub fn piece(rows: &'a Rows, j: usize, rest: Vector3) -> Hull<'a> {
        Hull { rows, row: j, pieces: vec![j], velocity: add(rows.velocities[j], rest), turn: Turn::steady(rows.angular[j]) }
    }

    /// The least room between the way and the hull in the next `far_s` s, m, or `beat` once it is no more than that; and when the skin
    /// comes within `reach`, if it does. `at` is where the way is after so many seconds against the hull's place, as if the hull stood
    /// still, and `speed` the most it moves by then, m/s. The hull turns on, or stands as it is unless `turning`.
    pub fn follow(
        &self,
        at: impl Fn(f64) -> Vector3,
        speed: impl Fn(f64) -> f64,
        reach: f64,
        far_s: f64,
        beat: f64,
        turning: bool,
    ) -> (f64, Option<f64>) {
        let hull_at = self.rows.positions[self.row];
        let mut least = f64::INFINITY;
        let mut t = 0.0;
        while t <= far_s {
            let at = at(t);
            // Where it is against the hull as that stands by then: turned back into the hull as it stands now.
            let (angle, rate) = if turning { self.turn.at(t) } else { (0.0, 0.0) };
            let seen = add(hull_at, if angle > 0.0 { rotated(at, self.turn.axis, -angle as f32) } else { at });
            // Most of the way there is no need to look at the skin: it lies within the hull's bounds.
            let bound = f64::from(length(at)) - self.rows.radii[self.row];
            let mut gap = f64::INFINITY;
            if bound > 2.0 * CLEAR_M + reach {
                gap = bound;
            } else {
                for &j in &self.pieces {
                    gap = surface::gap_to(self.rows, j, seen, self.rows.surface(j).is_some_and(|s| s.sweeps()), gap);
                }
            }
            least = least.min(gap);
            if gap <= reach {
                return (least, Some(t));
            }
            if least <= beat {
                return (beat, None);
            }
            let closing = speed(t) + rate * f64::from(length(at)) + 1.0;
            t += ((gap - reach) / closing).max(STEP_S);
        }
        (least, None)
    }
}
