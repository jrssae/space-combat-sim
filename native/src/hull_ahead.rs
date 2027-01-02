//! A way through the next seconds followed against a big hull, or a piece of one, as that flies on and turns: how near it comes and
//! when the skin is met. Whoever flies the way gives where it is by then: a pilot looking for a way out (`brain_behaviours`), and a
//! dock that asks whether something lies across its lane (`dock_kernels`). Engine-free (test_sim_core reads this file).
use godot::builtin::Vector3;

use crate::rows::{FLAG_TIER, Rows};
use crate::surface;
use crate::v3::{add, div_s, dot, length, rotated, scale, sub, xform};

/// The finest step along a way, s.
pub const STEP_S: f64 = 0.08;
/// Farther off than twice this from the hull's bounds nobody asks for more than that it is far, m.
pub const CLEAR_M: f64 = 60.0;
/// A turn that has just begun grows to a big hull's full rate, rad/s.
const FULL_RATE: f64 = 0.55;
/// Less growth than this is a steady turn's noise, rad/s2, unless it speeds the ends of a long hull up by this much, m/s2. Such a hull takes
/// its time: what it gains it goes on gaining this much longer, s.
const NOISE: f64 = 0.05;
const NOISE_MPS2: f64 = 30.0;
const GROWS_S: f64 = 3.0;

/// What row `j` turns about as it flies on, World: its center of mass. The low-attention tier turns its own about their origin.
pub fn turns_about(rows: &Rows, j: usize) -> Vector3 {
    match rows.surface(j) {
        Some(s) if s.middle != Vector3::ZERO && rows.flags[j] & FLAG_TIER == 0 => add(rows.positions[j], xform(&rows.bases[j], s.middle)),
        _ => rows.positions[j],
    }
}

/// A hull's turn as it goes on: about `axis`, at `rate` rad/s now, growing by `gain` rad/s2 up to `top`. `bends`: how the spin of a long
/// hull changes, rad/s2 in the World, its axis with it, as when it stops one turn and begins another.
pub struct Turn {
    pub axis: Vector3,
    pub rate: f64,
    pub gain: f64,
    pub top: f64,
    pub bends: Vector3,
}

impl Turn {
    /// A turn at `spin` that stays as it is.
    pub fn steady(spin: Vector3) -> Turn {
        Turn::seen(spin, spin, 0.0, 0.0)
    }

    /// The turn at `spin` that was `last_spin` `since` s ago, of a hull that reaches `radius` m.
    pub fn seen(spin: Vector3, last_spin: Vector3, since: f64, radius: f64) -> Turn {
        let grown = if since > 0.0 && since < 0.5 { div_s(sub(spin, last_spin), since as f32) } else { Vector3::ZERO };
        let rate = f64::from(length(spin));
        let axis = if rate < 1e-4 { Vector3::ZERO } else { div_s(spin, rate as f32) };
        let gain = f64::from(dot(grown, axis)).max(0.0);
        let steady = Turn { axis, rate: if rate < 1e-4 { 0.0 } else { rate }, gain: 0.0, top: rate, bends: Vector3::ZERO };
        if gain >= NOISE {
            return Turn { gain, top: rate.max(FULL_RATE).max(rate + 0.5 * gain), ..steady };
        }
        let change = f64::from(length(grown));
        if change < NOISE && change * radius >= NOISE_MPS2 {
            return Turn { gain, top: rate + GROWS_S * gain, bends: grown, ..steady };
        }
        steady
    }

    /// Whether it turns at all.
    pub fn turns(&self) -> bool {
        self.rate > 0.0 || self.bends != Vector3::ZERO
    }

    /// The turn from now to `t` s on, rad about the World's axes, and how fast it turns by then, rad/s.
    fn turned(&self, t: f64) -> (Vector3, f64) {
        if self.bends == Vector3::ZERO {
            let (angle, rate) = self.at(t);
            return (scale(self.axis, angle as f32), rate);
        }
        let grows = t.min(GROWS_S);
        let (now, then) = (scale(self.axis, self.rate as f32), scale(self.bends, grows as f32));
        let spin = add(now, then);
        (add(scale(add(now, scale(then, 0.5)), grows as f32), scale(spin, (t - grows) as f32)), f64::from(length(spin)))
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

/// A hull near enough to be met: its rows, its own and its pieces', and how it turns.
pub struct Hull<'a> {
    pub rows: &'a Rows,
    pub row: usize,
    pub pieces: Vec<usize>,
    pub turn: Turn,
}

impl<'a> Hull<'a> {
    /// The hull of row `j` with the pieces that ride on it.
    pub fn whole(rows: &'a Rows, j: usize, turn: Turn) -> Hull<'a> {
        let carried = rows.carried.iter().filter(|e| e.1 as usize == j).map(|e| e.0 as usize);
        Hull { rows, row: j, pieces: std::iter::once(j).chain(carried).collect(), turn }
    }

    /// The piece of a wreck in row `j`.
    pub fn piece(rows: &'a Rows, j: usize) -> Hull<'a> {
        Hull { rows, row: j, pieces: vec![j], turn: Turn::steady(rows.angular[j]) }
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
        let middle = sub(turns_about(self.rows, self.row), hull_at);
        let mut least = f64::INFINITY;
        let mut t = 0.0;
        while t <= far_s {
            let at = at(t);
            // Where it is against the hull as that stands by then: turned back into the hull as it stands now.
            let (turned, rate) = if turning { self.turn.turned(t) } else { (Vector3::ZERO, 0.0) };
            let angle = length(turned);
            let seen = add(hull_at, if angle > 0.0 { add(middle, rotated(sub(at, middle), div_s(turned, angle), -angle)) } else { at });
            // Most of the way there is no need to look at the skin: it lies within the hull's bounds.
            let bound = f64::from(length(at)) - self.rows.radii[self.row] - 2.0 * f64::from(length(middle));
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
            let closing = speed(t) + rate * f64::from(length(sub(at, middle))) + 1.0;
            t += ((gap - reach) / closing).max(STEP_S);
        }
        (least, None)
    }
}

#[cfg(test)]
mod tests {
    use std::collections::HashMap;
    use std::sync::Arc;

    use godot::builtin::{Basis, Vector3};

    use super::*;

    // A bar 2 km long and 40 m wide that turns at 0.1 rad/s about `middle`, a point of its own.
    fn bar(middle: Vector3) -> Rows {
        let packed = [0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 20.0, 20.0, 1000.0];
        let mut made = surface::from_packed(&packed, 0.0);
        made.middle = middle;
        let mut rows = Rows { surfaces: Some(Arc::new(HashMap::from([(7, Arc::new(made))]))), ..Rows::default() };
        rows.add_still(7, Basis::IDENTITY, Vector3::ZERO, 1001.0);
        rows.flags.push(0);
        rows.angular[0] = Vector3::new(0.0, 0.1, 0.0);
        rows
    }

    fn met_s(middle: Vector3) -> f64 {
        let rows = bar(middle);
        let hull = Hull::whole(&rows, 0, Turn::steady(rows.angular[0]));
        // A ship that hangs 300 m beside the bow.
        hull.follow(|_| Vector3::new(-300.0, 0.0, -900.0), |_| 0.0, 1.0, 10.0, f64::NEG_INFINITY, true).1.expect("the bow comes round")
    }

    #[test]
    fn a_hull_turns_about_its_center_of_mass() {
        // The bow is a third farther from a center of mass 500 m aft, and comes round that much sooner.
        let (about_origin, about_middle) = (met_s(Vector3::ZERO), met_s(Vector3::new(0.0, 0.0, 500.0)));
        assert!((about_origin - 3.0).abs() < 0.15, "{about_origin}");
        assert!((about_middle - 1.96).abs() < 0.15, "{about_middle}");
    }

    #[test]
    fn a_long_hull_that_slowly_gathers_way_is_no_steady_one() {
        let seen = |gain: f32, radius: f64| Turn::seen(Vector3::new(0.0, 0.03 + 0.1 * gain, 0.0), Vector3::new(0.0, 0.03, 0.0), 0.1, radius);
        assert!((seen(0.02, 3500.0).gain - 0.02).abs() < 1e-4, "its ends gain 70 m/s in a second");
        assert!((seen(0.02, 3500.0).turned(5.0).1 - 0.092).abs() < 1e-3, "and it goes on a while");
        assert_eq!(seen(0.02, 700.0).gain, 0.0, "a shorter one's noise");
        assert!(seen(0.06, 700.0).gain > 0.05);
    }

    #[test]
    fn a_long_hull_that_turns_back_is_seen_to() {
        // It yaws one way at 0.03 rad/s, and less by 0.02 each second: three seconds on it turns the other way.
        let turn = Turn::seen(Vector3::new(0.0, 0.03, 0.0), Vector3::new(0.0, 0.032, 0.0), 0.1, 3500.0);
        assert!(turn.turned(1.0).0.y > 0.0 && turn.turned(5.0).0.y < -0.03, "{:?}", turn.turned(5.0));
        assert!((turn.turned(5.0).1 - 0.03).abs() < 1e-3);
    }
}
