//! A capital ship's way round the rocks ahead (Q148, §22.22): a rock is a lethal ram for any hull, so at every think the
//! course its helm is to fly (the brain's, or the caller's orders) goes through the fighters' avoidance filter
//! (`pilot::avoid`) over the rocks it could meet, and a course the filter bends becomes the helm's detour until the next think.
//!
//! - **Which rocks.** Those whose surface comes within the hull's reach of the straight lines it would fly at its wished
//!   velocity, and then at the detour, over its look-ahead: long enough to turn its bow a quarter turn and slide its own
//!   width aside on its mains, so a slow 300 m hull starts round a rock while a fighter would still fly on. Mines are left
//!   to their own rules.
//! - **Close rocks.** When the filter's summed dodges still lead into a rock (two close ones pushing opposite ways), it takes
//!   the straight line nearest its way that clears every rock within its look-ahead, tried cone by cone round that way.
//! - **How.** It only turns: the dodge adds a sideways velocity and never slows it (a hull with no retros would have to
//!   turn its stern to the rocks to brake). The bow follows the bent course, leaning into the bend so the mains help the
//!   side thrusters, but on a gravitic hull, which pushes as hard every way and keeps the bow it was told.
//! - **Cost.** One grid query per capital per think (5 Hz) over the cells its look-ahead reaches, and the search's 64 lines
//!   only among close rocks.
//!
//! Engine-free (the guard in test_sim_core reads this file): plain rows and numbers in, plain numbers out. No randomness:
//! a dead-on rock is passed on the side the ship's seeded tie picks.
use std::f64::consts::FRAC_PI_2;

use godot::builtin::Vector3;

use super::gaps;
use super::stations::round;
use crate::brain_maths::lean_toward;
use crate::capital_helm::{HORIZON_S, HelmSpec};
use crate::kernels::contact::{self, Grid, Query, View, Work};
use crate::kernels::pilot::{self, MARGIN_M};
use crate::rows::Rows;
use crate::v3::{clampf, cross, dot, length, length_squared, maxf, minf, normalized, rotated, scale, sub};

/// Room kept from a rock past the fighters' margin, m: a big hull answers its helm late, and its sphere is rounder than it.
pub const PAD_M: f64 = 60.0;
/// The look-ahead's bounds, s.
pub const LOOK_MIN_S: f64 = 20.0;
pub const LOOK_MAX_S: f64 = 90.0;
/// The settle added to a quarter turn and a slide aside, s.
const SETTLE_S: f64 = 5.0;
/// The largest rock a belt lays out, m: the slide aside is sized to pass it.
const ROCK_MAX_M: f64 = 150.0;
/// The most rocks weighed at once, the nearest (a belt's rocks lie hundreds of meters apart).
const ROCKS_NEAR: i64 = 96;
/// The same where a hull threads a field by its girth, and has to see all of its range: a rock left out is one it flies into.
const GAP_ROCKS: i64 = 400;
/// How far a hull at a field whose rocks lie close for it looks for a gap at least, in its own radii.
const GAP_LOOK_RADII: f64 = 4.0;
/// Below this speed, m/s, nothing is closed on fast enough to steer round (the filter's own floor).
const MOVING_MPS: f64 = 3.0;
/// The most a bow leans off its course so its mains help its side thrusters bend its way, rad (60 degrees).
pub const LEAN_MAX_RAD: f64 = std::f64::consts::FRAC_PI_3;

/// The look-ahead of a hull flying `spec`'s helm with a sphere of `radius`, s: a quarter turn from rest, a slide aside past
/// the largest rock on the better of its mains and side thrusters, and a settle.
pub fn look_ahead_s(spec: &HelmSpec, radius: f64) -> f64 {
    let cap = &spec.cap;
    let rate = maxf(minf(f64::from(cap.rate_max.x), f64::from(cap.rate_max.y)), 1e-3);
    let alpha = maxf(minf(f64::from(cap.alpha_max.x), f64::from(cap.alpha_max.y)), 1e-4);
    let turn_s = FRAC_PI_2 / rate + rate / alpha;
    let push = maxf(maxf(cap.a_main, minf(cap.a_rcs_x, cap.a_rcs_y)), 1e-3);
    let slide_s = (2.0 * (radius + PAD_M + ROCK_MAX_M + MARGIN_M) / push).sqrt();
    clampf(turn_s + slide_s + SETTLE_S, LOOK_MIN_S, LOOK_MAX_S)
}

/// How far the hull on row `r` looks for gaps, m: some of its own radii, or as far as it flies in its look-ahead.
pub(super) fn gap_range_m(spec: &HelmSpec, rows: &Rows, r: usize) -> f64 {
    let radius = rows.radii[r];
    maxf(GAP_LOOK_RADII * radius, radius + look_ahead_s(spec, radius) * f64::from(length(rows.velocities[r])))
}

/// The detour of the capital on row `r` (a hull of `spec`, its seeded tie `tie_hash`) whose helm is to hold `heading` (World,
/// unit; zero: the bow as it lies) and `wish` (the rows' frame, against the World's rest): the heading and velocity (rows'
/// frame) that go round the rocks ahead, or none when the way is clear. `previous` is the detour's velocity it flies now
/// (rows' frame), kept among close rocks while it stays clear. `inside`: it is at a field whose rocks lie close for its sphere
/// (`fields`) and goes from gap to gap (`gaps`), so far, m, to where it is bound. `query` is the caller's scratch.
#[allow(clippy::too_many_arguments)]
pub fn detour(
    spec: &HelmSpec,
    rows: &Rows,
    grid: &Grid,
    query: &mut Query,
    r: usize,
    heading: Vector3,
    wish: Vector3,
    previous: Option<Vector3>,
    tie_hash: i64,
    inside: Option<f64>,
) -> Option<(Vector3, Vector3)> {
    let told = gaps::Told { heading, wish, previous, to_go: inside.unwrap_or(f64::INFINITY) };
    if inside.is_some() {
        let mut near = Vec::new();
        let range_m = gap_range_m(spec, rows, r);
        rocks_near(rows, grid, query, r, range_m, GAP_ROCKS, &mut near);
        // With room for its whole sphere on its way, and on the way it flies still, it lies and flies as it is told.
        let (look_s, radius, mut met) = (look_ahead_s(spec, rows.radii[r]), rows.radii[r] + PAD_M, Vec::new());
        let meets = |v: Vector3, met: &mut Vec<i32>| {
            on_line(rows, &near, rows.positions[r], v, look_s, radius, met);
            !met.is_empty()
        };
        if !meets(wish, &mut met) && !meets(rows.velocities[r], &mut met) {
            return None;
        }
        return gaps::through(spec, rows, &near, range_m, r, &told, tie_hash);
    }
    if f64::from(length(wish)) < MOVING_MPS {
        return None;
    }
    // It only turns: the course is weighed at the speed it already has when that is more (a big hull sheds speed slowly,
    // one with no retros only by turning its stern to the rocks), so a detour never asks it to slow.
    let (speed, own) = (f64::from(length(wish)), f64::from(length(rows.velocities[r])));
    let wish_in = wish;
    let wish = if own > speed { scale(wish, (own / speed) as f32) } else { wish };
    let speed = maxf(speed, own);
    let radius = rows.radii[r] + PAD_M;
    let look_s = look_ahead_s(spec, rows.radii[r]);
    let mut near = Vec::new();
    rocks_near(rows, grid, query, r, speed * look_s + radius + MARGIN_M, ROCKS_NEAR, &mut near);
    let mut rocks = Vec::new();
    on_line(rows, &near, rows.positions[r], wish, look_s, radius, &mut rocks);
    if rocks.is_empty() {
        return None;
    }
    let cap = &spec.cap;
    let ship = pilot::Ship {
        position: rows.positions[r],
        velocity: rows.velocities[r],
        radius,
        // No retro figure: the look-ahead, not a stopping distance, says how far ahead a rock counts.
        a_retro: 0.0,
        rate_max_x: f64::from(cap.rate_max.x),
        rate_max_y: f64::from(cap.rate_max.y),
        a_rcs_x: cap.a_rcs_x,
        a_rcs_y: cap.a_rcs_y,
        tie_hash,
    };
    let mut v_des = pilot::avoid(rows, &ship, &[], &rocks, 0, wish).v_des;
    // The bent course may meet rocks the straight one passes: they are weighed too, once.
    let mut more = Vec::new();
    on_line(rows, &near, rows.positions[r], v_des, look_s, radius, &mut more);
    if more.iter().any(|j| !rocks.contains(j)) {
        rocks.extend(more.iter().filter(|j| !rocks.contains(j)).copied().collect::<Vec<_>>());
        rocks.sort_unstable();
        v_des = pilot::avoid(rows, &ship, &[], &rocks, 0, wish).v_des;
    }
    if v_des == wish {
        return None;
    }
    // Dodges that cancel each other's way on leave it its speed, not a stop it could not make.
    let bent = f64::from(length(v_des));
    if bent > 1e-6 {
        v_des = scale(v_des, (speed / bent) as f32);
    }
    // Among close rocks the summed dodges can still lead into one: then the way it already flies while that stays clear (a
    // big hull does not swing from gap to gap), else the straight line nearest the wish that clears every rock near enough
    // to matter, or failing that the one that keeps furthest from them.
    let at = rows.positions[r];
    if clearance(rows, &near, at, v_des, look_s, radius) < 0.0 {
        v_des = match previous {
            Some(v) if f64::from(length(v)) > MOVING_MPS && clearance(rows, &near, at, v, look_s, radius) >= 0.0 => {
                scale(normalized(v), speed as f32)
            }
            _ => clear_way(rows, &near, at, wish, look_s, radius, tie_hash, v_des),
        };
        // No line clears its sphere at this speed: a hull that can push backward slows and goes through bow first.
        if spec.retros
            && clearance(rows, &near, at, v_des, look_s, radius) < 0.0
        {
            return gaps::through(spec, rows, &near, speed * look_s, r, &told, tie_hash);
        }
    }
    let mut bow = bent_heading(spec, heading, wish_in, v_des);
    // Its side thrusters alone bend a big hull's way slowly: the bow leans into the bend so its mains help, as a fighter's
    // nose leans in formation. A gravitic hull pushes as hard every way and keeps its bow.
    if !spec.gravitic {
        let accel = scale(sub(v_des, rows.velocities[r]), (1.0 / HORIZON_S) as f32);
        bow = lean_toward(bow, accel, minf(cap.a_rcs_x, cap.a_rcs_y), LEAN_MAX_RAD);
    }
    Some((bow, v_des))
}

/// The cones round the wished way the search tries, degrees, nearest first, on each the bearings of `round`.
pub(super) const CONES_DEG: [f64; 8] = [6.0, 12.0, 20.0, 30.0, 42.0, 56.0, 72.0, 90.0];

// The search's answer: of the lines at the wish's speed round its way, cone by cone, the clear one that keeps furthest
// from the rocks in the first cone that has one; with none clear, the line (`fallback` among them) that keeps furthest.
#[allow(clippy::too_many_arguments)]
fn clear_way(
    rows: &Rows,
    near: &[i32],
    at: Vector3,
    wish: Vector3,
    look_s: f64,
    radius: f64,
    tie_hash: i64,
    fallback: Vector3,
) -> Vector3 {
    let speed = length(wish);
    let mut best = (clearance(rows, near, at, fallback, look_s, radius), fallback);
    for cone in CONES_DEG {
        let mut ring_best: Option<(f64, Vector3)> = None;
        for line in round(normalized(wish), cone, tie_hash) {
            let v = scale(line, speed);
            let room = clearance(rows, near, at, v, look_s, radius);
            if room >= 0.0 && ring_best.is_none_or(|(b, _)| room > b) {
                ring_best = Some((room, v));
            }
            if room > best.0 {
                best = (room, v);
            }
        }
        if let Some((_, v)) = ring_best {
            return v;
        }
    }
    best.1
}

// How much room the line from `at` along `velocity` for `look_s` leaves the rock among `near` it comes closest to, m past
// `radius` and the margin (negative: it meets one).
fn clearance(rows: &Rows, near: &[i32], at: Vector3, velocity: Vector3, look_s: f64, radius: f64) -> f64 {
    let run = scale(velocity, look_s as f32);
    let len_sq = f64::from(length_squared(run));
    near.iter().fold(f64::INFINITY, |room, &j| {
        let j = j as usize;
        let to = sub(rows.positions[j], at);
        let t = if len_sq > 1e-9 { clampf(f64::from(dot(to, run)) / len_sq, 0.0, 1.0) } else { 0.0 };
        let miss = f64::from(length(sub(to, scale(run, t as f32))));
        minf(room, miss - rows.radii[j] - radius - MARGIN_M)
    })
}

// The bow for the bent course: a gravitic hull keeps the one it was told; any other turns it as the course turned (onto the
// course itself when it was told none).
pub(super) fn bent_heading(spec: &HelmSpec, heading: Vector3, wish: Vector3, v_des: Vector3) -> Vector3 {
    let told = f64::from(length_squared(heading)) > 1e-12;
    if spec.gravitic && told {
        return heading;
    }
    let (from, to) = (normalized(wish), normalized(v_des));
    if !told {
        return to;
    }
    let axis = cross(from, to);
    let sin = f64::from(length(axis));
    if sin < 1e-6 {
        return heading;
    }
    let angle = libm::atan2(sin, f64::from(dot(from, to)));
    normalized(rotated(heading, scale(axis, (1.0 / sin) as f32), angle as f32))
}

// The rocks (row indices, ascending) whose surface lies within `range` of row `r`, the nearest `most` of them, into
// `out`. No mine: none counts with no friendly row.
fn rocks_near(rows: &Rows, grid: &Grid, query: &mut Query, r: usize, range: f64, most: i64, out: &mut Vec<i32>) {
    let view = View {
        body_ids: &rows.body_ids,
        positions: &rows.positions,
        body_faction: &rows.faction_ix,
        body_flags: &rows.flags,
        observer: rows.faction_ix[r],
        is_ship: &rows.rigid,
        reach: &rows.reach,
        is_static: &rows.is_static,
        is_mine: &rows.is_mine,
        radii: &rows.radii,
        bolt_positions: &[],
        bolt_velocities: &[],
        bolt_faction: &[],
        bolt_shooters: &[],
        spared: None,
    };
    let mut work = Work { grid, query };
    contact::statics_into(&view, &mut work, &[], rows.body_ids[r], rows.positions[r], most, range, out);
}

// Those of `near` whose surface comes within `radius` plus the margin of the line from `at` along `velocity` for `look_s`,
// into `out` (ascending).
fn on_line(rows: &Rows, near: &[i32], at: Vector3, velocity: Vector3, look_s: f64, radius: f64, out: &mut Vec<i32>) {
    out.clear();
    out.extend(near.iter().copied().filter(|&j| clearance(rows, &[j], at, velocity, look_s, radius) < 0.0));
}

#[cfg(test)]
mod tests;
