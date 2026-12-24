//! How fast a guided round flies and turns through its life. One that speeds up leaves its tube slowly, turns fast while slow, and
//! reaches its top speed evenly over a few seconds; a plain one flies at its top speed all along. Whatever needs a round's speed
//! asks here: the leads, the reach, the arrival times, and the interceptors' aim at a round still speeding up (`Thrust`).
//! Engine-free (test_sim_core reads this file).

use godot::builtin::Vector3;

use crate::brain_maths::{Lead, solve};
use crate::rows::{Bolts, Thrust};
use crate::v3::{add, dist_sq, length, scale};

/// How often a lead is worked out again with the mean speed of its own way: each pass moves it a tenth as far as the last.
const LEAD_PASSES: usize = 4;

/// A round's speeds (m/s) and turn rates (rad/s): at launch, and from `over_s` on. `over_s` 0: at its top speed from the start.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Pace {
    pub launch_mps: f64,
    pub top_mps: f64,
    pub over_s: f64,
    pub launch_turn_rad_s: f64,
    pub turn_rad_s: f64,
}

impl Pace {
    pub fn speeds_up(&self) -> bool {
        self.over_s > 0.0
    }

    // How far it is on its way to its top speed at `age_s`, 0 to 1.
    fn share(&self, age_s: f64) -> f64 {
        if self.speeds_up() { (age_s / self.over_s).clamp(0.0, 1.0) } else { 1.0 }
    }

    pub fn speed_at(&self, age_s: f64) -> f64 {
        self.launch_mps + (self.top_mps - self.launch_mps) * self.share(age_s)
    }

    pub fn turn_at(&self, age_s: f64) -> f64 {
        self.launch_turn_rad_s + (self.turn_rad_s - self.launch_turn_rad_s) * self.share(age_s)
    }

    /// How far it has flown at `age_s`, m.
    pub fn flown_m(&self, age_s: f64) -> f64 {
        if !self.speeds_up() {
            return self.top_mps * age_s;
        }
        let rising = age_s.min(self.over_s);
        0.5 * (self.launch_mps + self.speed_at(rising)) * rising + self.top_mps * (age_s - rising)
    }

    /// How long it takes for the next `way_m` from `age_s` on, s.
    pub fn time_for(&self, way_m: f64, age_s: f64) -> f64 {
        let left_s = if self.speeds_up() { (self.over_s - age_s).max(0.0) } else { 0.0 };
        if left_s <= 0.0 {
            return way_m / self.top_mps.max(1.0);
        }
        let gain = (self.top_mps - self.launch_mps) / self.over_s;
        time_over(way_m, self.speed_at(age_s), gain, left_s)
    }

    /// The lead on a target at `to` moving at `target_velocity` for this round, `age_s` old at `from` on a frame moving at
    /// `velocity`, met within `life_s`: as `solve`, at the mean speed of the way there.
    pub fn lead(&self, from: Vector3, velocity: Vector3, to: Vector3, target_velocity: Vector3, age_s: f64, life_s: f64) -> Lead {
        if !self.speeds_up() || age_s >= self.over_s {
            return solve(from, velocity, to, target_velocity, self.top_mps, life_s);
        }
        let mean = |way_m: f64| way_m / self.time_for(way_m, age_s).max(1e-6);
        let mut speed = mean(f64::from(dist_sq(to, from)).sqrt().max(1.0));
        let mut lead = solve(from, velocity, to, target_velocity, speed, life_s);
        for _ in 1..LEAD_PASSES {
            if !lead.ok {
                break;
            }
            speed = mean((speed * lead.t).max(1.0));
            lead = solve(from, velocity, to, target_velocity, speed, life_s);
        }
        lead
    }
}

// How long `way_m` takes at `speed` now, gaining `gain` a second for `left_s` more and then holding.
fn time_over(way_m: f64, speed: f64, gain: f64, left_s: f64) -> f64 {
    let rise_m = (speed + 0.5 * gain * left_s) * left_s;
    if way_m >= rise_m {
        return left_s + (way_m - rise_m) / (speed + gain * left_s).max(1.0);
    }
    // The root of `gain/2 t^2 + speed t = way`, written so that it holds with no gain too.
    2.0 * way_m / (speed + (speed * speed + 2.0 * gain * way_m).max(0.0).sqrt()).max(1e-6)
}

fn thrust_of(bolts: &Bolts, p: usize) -> Option<&Thrust> {
    bolts.thrusts.iter().find(|t| t.bolt == bolts.ids[p])
}

// What the thrust adds to a straight way over the next `t` seconds: it gains until it ends, then keeps what it has.
fn gained(thrust: &Thrust, t: f64) -> Vector3 {
    let rising = t.min(thrust.left_s).max(0.0);
    scale(thrust.accel, (rising * (t - 0.5 * rising)) as f32)
}

/// Shot `p`'s mean velocity over the next `t` seconds, flying straight on.
pub fn mean_velocity(bolts: &Bolts, p: usize, t: f64) -> Vector3 {
    let now = bolts.velocities[p];
    thrust_of(bolts, p).map_or(now, |thrust| add(now, scale(gained(thrust, t), (1.0 / t) as f32)))
}

/// How soon shot `p` has flown the share `share` of its straight way over the next `t` seconds, s.
pub fn time_along(bolts: &Bolts, p: usize, share: f64, t: f64) -> f64 {
    if thrust_of(bolts, p).is_none() {
        return share * t;
    }
    time_for(bolts, p, share * t * f64::from(length(mean_velocity(bolts, p, t))))
}

/// How long shot `p` takes for the next `way_m`, s.
pub fn time_for(bolts: &Bolts, p: usize, way_m: f64) -> f64 {
    let speed = f64::from(length(bolts.velocities[p])).max(1.0);
    thrust_of(bolts, p).map_or(way_m / speed, |t| time_over(way_m, speed, f64::from(length(t.accel)), t.left_s))
}

/// The lead of a pulse of `speed` and `life_s` thrown from `from` on a frame moving at `velocity`, at where shot `p` will be from
/// `wait_s` on.
pub fn lead_on(bolts: &Bolts, p: usize, from: Vector3, velocity: Vector3, wait_s: f64, speed: f64, life_s: f64) -> Lead {
    let start = add(bolts.positions[p], scale(bolts.velocities[p], wait_s as f32));
    let steady = solve(from, velocity, start, bolts.velocities[p], speed, life_s);
    let Some(thrust) = thrust_of(bolts, p) else {
        return steady;
    };
    let mut lead = steady;
    for _ in 1..LEAD_PASSES {
        if !lead.ok {
            break;
        }
        // The place it would have started from to be there at the meeting without its thrust.
        lead = solve(from, velocity, add(start, gained(thrust, wait_s + lead.t)), bolts.velocities[p], speed, life_s);
    }
    lead
}

#[cfg(test)]
mod tests;
