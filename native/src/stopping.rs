//! How a ship comes to rest at a point ahead of it: on its retros with its nose on the way, or turned about on its main engines. The
//! turn takes a heavy hull a minute or more, and the ship flies on meanwhile, so it has to begin that much earlier. One rule for every
//! pilot told to wait somewhere, from the ship's own turn rate, how fast it gathers it, and its engines at the mass it has now.
use std::f64::consts::{FRAC_PI_2, PI};

use crate::brain_maths::Capability;

/// The share of its engines a ship counts on for a stop.
const SHARE: f64 = 0.85;
/// The nose this near the way it is to lie counts as there, rad.
const THERE_RAD: f64 = 0.1;

/// How long the nose takes to come round by `angle` rad from rest to rest: up to its turn rate and down again, s.
pub fn turn_time(cap: &Capability, angle: f64) -> f64 {
    let rate = f64::from(cap.rate_max.x.min(cap.rate_max.y)).max(0.01);
    let alpha = f64::from(cap.alpha_max.x.min(cap.alpha_max.y));
    if alpha <= 0.0 {
        angle / rate
    } else if rate * rate / alpha <= angle {
        angle / rate + rate / alpha
    } else {
        2.0 * (angle / alpha).sqrt()
    }
}

fn round_s(cap: &Capability, angle: f64) -> f64 {
    if angle <= THERE_RAD { 0.0 } else { turn_time(cap, angle) }
}

/// How far a ship flies on that stops from `mps`, its nose `off_course` rad off the way it flies: with its nose on that way, on its
/// retros; and turned about, on its main engines. The turn it still has to make is counted at full speed.
pub fn ways_to_stop_m(cap: &Capability, mps: f64, off_course: f64) -> (f64, f64) {
    let on = |accel: f64, turn: f64| mps * round_s(cap, turn) + mps * mps / (2.0 * SHARE * accel.max(0.01));
    (on(cap.a_retro, off_course), on(cap.a_main, PI - off_course))
}

/// The fastest a ship that turns about still stops from within `room_m`, m/s (`ways_to_stop_m` the other way round).
pub fn about_mps(cap: &Capability, room_m: f64, off_course: f64) -> f64 {
    let a = SHARE * cap.a_main.max(0.01);
    let at = a * round_s(cap, PI - off_course);
    (at * at + 2.0 * a * room_m.max(0.0)).sqrt() - at
}

/// Whether a ship at `mps` with `room_m` left brakes turned about now. It does so when its retros no longer stop it in that room and
/// its main engines stop it sooner, from the last moment the turn leaves room for; once most of the way round it stays about.
pub fn brakes_about(cap: &Capability, room_m: f64, mps: f64, off_course: f64) -> bool {
    let (nose_first, about) = ways_to_stop_m(cap, mps, off_course);
    nose_first > room_m && about < nose_first && (about >= room_m || off_course > FRAC_PI_2)
}

#[cfg(test)]
mod tests;
