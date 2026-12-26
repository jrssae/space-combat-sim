//! In gun range a warship keeps its bow where its fight wants it and brakes on its thrusters. A hull whose backward thrust is weak turned
//! right round to brake on its mains, its guns away from its target for most of a minute.
//!
//! - **It slows in time** (`pace`). It closes no faster than those thrusters stop it in, the bow held, at the range it fights from. One
//!   with weak ones comes on at full speed, turns about once, before its guns reach, and is round again when they do.
//! - **It holds its bow** (`holds`, the helm's `steady`) with its target within its guns' reach. The rocks', fields' and stations'
//!   detours, a move for a clear shot that turns the hull, orders and a withdrawal are flown as before, turning about where they must.
//! - **But for a foe that stops dead in a chase.** Where its thrusters would stop it only far inside the range it fights from (`runs_past`)
//!   it turns about once, slows on its mains and is round again. So it does short of any hull it would ram.
//!
//! Engine-free (the guard in test_sim_core reads this file): plain rows and numbers in, plain numbers out. No randomness.
use godot::builtin::Vector3;

use super::apart::between_bars;
use super::attitude::nose;
use super::clear_shot::{bar_of, turn_s};
use super::{CapitalJob, CapitalSpec};
use crate::capital_helm::HelmSpec;
use crate::rows::Rows;
use crate::station_target::is_station;
use crate::v3::{add, dot, length, maxf, minf, normalized, scale, sub};

/// The share of its thrust a stop is planned with.
const SHARE: f64 = 0.7;
/// Turning about against a ram, it goes on until it could stop with this share.
const SURE_SHARE: f64 = 0.35;
/// In reach already, its target counts as in reach up to this many of its guns' ranges.
const KEPT_RANGES: f64 = 1.05;
/// Slow enough for its thrusters within this much, m/s: a burn on the mains takes long over the last of it.
const SLOW_MPS: f64 = 3.0;
/// Its own way at its foe may end this share of the range it fights from off it, the bow held.
const NEAR_SHARE: f64 = 0.7;
/// Up to this many of the ranges it fights from it is as good as there.
const AT_HOLD: f64 = 1.15;
/// Room its stop leaves between two hulls, m.
const ROOM_M: f64 = 60.0;

/// The push, m/s2, that a hull of `spec` with its bow along `bow` has against motion along `way`: its thrusters, backward and aside, or its
/// mains when it flies stern first.
pub fn brakes(spec: &HelmSpec, bow: Vector3, way: Vector3) -> f64 {
    let along = f64::from(dot(bow, way));
    let aside = (1.0 - along * along).max(0.0).sqrt();
    let lengthwise = if along > 0.0 {
        spec.cap.a_retro
    } else {
        spec.cap.a_main
    };
    1.0 / maxf(
        along.abs() / maxf(lengthwise, 1e-6),
        aside / maxf(minf(spec.cap.a_rcs_x, spec.cap.a_rcs_y), 1e-6),
    )
}

/// How fast a ship told to close at `mps` may do so `range_m` off its target, where it fights from `hold_m` off, its guns reach `guns_m`
/// and it brakes at `brake` in its fight.
pub fn pace(spec: &HelmSpec, mps: f64, range_m: f64, hold_m: f64, guns_m: f64, brake: f64) -> f64 {
    if !(spec.retros || spec.weak_retros) || range_m <= hold_m {
        return mps;
    }
    if !spec.retros && range_m > guns_m {
        let at_guns = stops_from(mps, guns_m - hold_m, brake);
        return if range_m > guns_m + slows_m(spec, mps, at_guns) {
            mps
        } else {
            at_guns
        };
    }
    stops_from(mps, range_m - hold_m, brake)
}

// The speed, `mps` at most, that `brake` stops within `far_m`.
fn stops_from(mps: f64, far_m: f64, brake: f64) -> f64 {
    minf(mps, (2.0 * SHARE * brake * maxf(far_m, 0.0)).sqrt())
}

// The way it flies turning about, slowing from `mps` to `to_mps` on its mains and coming round again.
fn slows_m(spec: &HelmSpec, mps: f64, to_mps: f64) -> f64 {
    let turn = turn_s(spec, std::f64::consts::PI);
    (mps + to_mps) * turn
        + maxf(mps * mps - to_mps * to_mps, 0.0) / (2.0 * SHARE * maxf(spec.cap.a_main, 1e-6))
}

/// Whether the capital `k` on row `r`, fighting row `j` at `at`, holds its bow and brakes on its thrusters alone: in reach of its target, and on the
/// last of its way there from when it is slow enough for them.
pub fn holds<F: Fn(i64) -> i64>(
    job: &CapitalJob,
    k: usize,
    rows: &Rows,
    row_of: &F,
    r: usize,
    j: usize,
    at: Vector3,
) -> bool {
    let e = &job.entries[k];
    let spec = &e.spec.helm;
    let way = sub(at, rows.positions[r]);
    let range_m = f64::from(length(way));
    let hold_m = job.tuning.stand_range_m(&e.spec, rows, r, j);
    let guns = guns_m(&e.spec, hold_m);
    let kept = if e.helm.steady { KEPT_RANGES } else { 1.0 };
    if !spec.weak_retros {
        return false;
    }
    if range_m > kept * guns {
        let dir = normalized(way);
        let mps = job.tuning.approach_mps;
        let at_guns = stops_from(mps, guns - hold_m, brakes(spec, dir, dir));
        let closing = f64::from(dot(sub(rows.velocities[r], rows.velocities[j]), dir));
        if closing > at_guns + SLOW_MPS || range_m > guns + slows_m(spec, mps, at_guns) {
            return false;
        }
    }
    let share = if e.helm.flipping { SURE_SHARE } else { SHARE };
    if runs_past(spec, rows, r, (j, at), job.rest, hold_m, e.helm.flipping) {
        return false;
    }
    let others = job
        .entries
        .iter()
        .filter_map(|o| usize::try_from(row_of(o.spec.body)).ok())
        .filter(|&o| o < rows.positions.len() && o != r);
    others
        .chain([j].into_iter().filter(|&j| !is_station(rows, j))) // it stops short of a station by itself (`stations`)
        .all(|o| stops_short(spec, rows, r, o, share))
}

// Whether the ship on row `r` runs on far inside `hold_m` of its foe on row `j` before its thrusters stop it, by its own speed: a foe that
// comes at it is no reason to turn its back. Once turned about (`turned`) about there it goes on till it is slow, so that a foe still slowing
// down does not make it turn again.
fn runs_past(
    spec: &HelmSpec,
    rows: &Rows,
    r: usize,
    (j, at): (usize, Vector3),
    rest: Vector3,
    hold_m: f64,
    turned: bool,
) -> bool {
    let near_m = NEAR_SHARE * hold_m;
    let way = sub(at, rows.positions[r]);
    let (range_m, dir) = (f64::from(length(way)), normalized(way));
    let own = sub(rows.velocities[r], rows.velocities[j]);
    let meets = f64::from(dot(own, dir));
    let closing = minf(meets, f64::from(dot(sub(rows.velocities[r], rest), dir)));
    if closing <= SLOW_MPS || range_m <= near_m && !turned {
        return false;
    }
    // It goes by its foe further off than that.
    let aside = f64::from(length(sub(own, scale(dir, meets as f32))));
    if range_m * aside > near_m * f64::from(length(own)) {
        return false;
    }
    turned && range_m <= AT_HOLD * hold_m
        || range_m - closing * closing / (2.0 * SHARE * brakes(spec, dir, dir)) < near_m
}

/// How far its guns reach, m: its main weapon's range, but never less than where it fights from.
pub fn guns_m(spec: &CapitalSpec, hold_m: f64) -> f64 {
    maxf(spec.main_range_m(), hold_m)
}

/// Whether the ship on row `r` stops short of the hull on row `o`, its bow held, or goes by it.
pub fn stops_short_of(spec: &HelmSpec, rows: &Rows, r: usize, o: usize) -> bool {
    stops_short(spec, rows, r, o, SHARE)
}

// Whether the ship on row `r`, its bow held, stops short of the hull on row `o` with `share` of its thrust, or goes by it.
fn stops_short(spec: &HelmSpec, rows: &Rows, r: usize, o: usize, share: f64) -> bool {
    let off = sub(rows.positions[r], rows.positions[o]);
    let own = sub(rows.velocities[r], rows.velocities[o]);
    let mps = f64::from(length(own));
    let far = f64::from(length(off)) - rows.radii[r] - rows.radii[o];
    let (bow, way) = (nose(&rows.bases[r]), normalized(own));
    let stop_m = mps * mps / (2.0 * share * brakes(spec, bow, way)) + ROOM_M;
    if mps < 1.0 || stop_m < far {
        return true;
    }
    // Where it passes nearest on its way to a stop.
    let along = minf(maxf(-f64::from(dot(off, way)), 0.0), stop_m);
    let (a, b) = (bar_of(rows, r), bar_of(rows, o));
    let there = add(off, scale(way, along as f32));
    between_bars(there, &a, bow, &b, nose(&rows.bases[o])).0 - a.half - b.half > ROOM_M
}

#[cfg(test)]
mod tests;
