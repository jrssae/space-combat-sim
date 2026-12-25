//! How a long hull threads a field of rocks without stopping (§22.22): it bends its way, bow first and at speed, onto the line
//! nearest where it is bound that its cross-section fits through.
//!
//! - **A line counts** when the hull, turning its bow onto it and sliding its motion over meanwhile, meets no rock on the way there,
//!   and has a free run ahead of it to stop in.
//! - **Which one.** Its own way as soon as that is open; else the line it flies while it can, edging off it where that gets tight; else,
//!   cone by cone round its way, the first that runs on as far as it looks, or failing that one with room to stop.
//! - **How fast.** As it is told, and slower, where bends are tighter, only when no line can be had at that. A hull whose retros are too
//!   weak to brake on turns end for end to slow, which among rocks swings its stern into one: it keeps its speed, and where no line is
//!   to be had it takes the bend that keeps it off the rocks longest.
//!
//! Engine-free (the guard in test_sim_core reads this file): plain rows and numbers in, plain numbers out. No randomness.
use godot::builtin::Vector3;

use super::clear_shot::{between, turn_s};
use super::gaps::{HINT_MPS, Hull};
use super::rocks::{CONES_DEG, PAD_M};
use super::stations::round;
use crate::capital_helm::HelmSpec;
use crate::v3::{add, dot, length, maxf, minf, normalized, scale, sub};

/// The shares of its told speed it tries, and of the rocks' pad.
const SPEEDS: [f64; 3] = [1.0, 0.7, 0.45];
const PADS: [f64; 2] = [1.0, 0.5];
/// The pad's share the line it flies already keeps, the least it holds that line with, and how far it edges off it, degrees.
const KEPT_PAD: f64 = 0.5;
const LEAST_PAD: f64 = 0.25;
const EDGE_DEG: f64 = 20.0;
/// The share of its thrust a bend and a stop are planned with.
const SHARE: f64 = 0.7;
/// Slow enough to turn on the spot, m/s, and the bow on its line (cosine).
const REST_MPS: f64 = 6.0;
const ON_COS: f32 = 0.95;
/// The steps a bend is looked at in at most, s and rad (8 degrees), and the longest bend, s.
const STEP_S: f64 = 1.0;
const STEP_RAD: f64 = 0.14;
const MOST_S: f64 = 40.0;
/// The widest cone round its way it bends onto at speed, degrees, and the furthest it turns its bow for a line (cosine): which way round
/// it would turn about is the helm's to say, so what that sweeps is not known.
const WIDEST_DEG: f64 = 60.0;
const WIDEST_COS: f32 = 0.0;

/// How far a hull of `spec` flies before it has stopped from `mps`, m: on its retros, or about on its mains where those are weak.
pub fn stop_m(spec: &HelmSpec, mps: f64) -> f64 {
    let on = |accel: f64| mps * mps / (2.0 * SHARE * maxf(accel, 1e-3));
    if spec.retros { on(spec.cap.a_retro) } else { on(spec.cap.a_main) + mps * turn_s(spec, std::f64::consts::PI) }
}

/// The bow and velocity (rows' frame) of a hull flying at `own` that bends its way among the rocks toward `way`, at `mps` or slower,
/// `to_go` m far, looking `range_m` ahead; none when it has to slow down first. `kept` is the line it flies now.
#[allow(clippy::too_many_arguments)]
pub(super) fn onto(
    spec: &HelmSpec,
    hull: &Hull,
    own: Vector3,
    (way, mps, to_go): (Vector3, f64, f64),
    kept: Option<Vector3>,
    range_m: f64,
    tie_hash: i64,
) -> Option<(Vector3, Vector3)> {
    let far_m = minf(range_m, to_go);
    // Nearly at rest it turns first: pushing while its bow swings round would drive it off its line.
    let turns = f64::from(length(own)) < REST_MPS;
    let fly = |line: Vector3, mps: f64| Some((line, scale(line, if turns && dot(hull.bow, line) < ON_COS { HINT_MPS } else { mps as f32 })));
    // Told to slow, a hull without real retros turns end for end to do it: it keeps the speed it has.
    let least = if spec.retros { 0.0 } else { maxf(mps, f64::from(length(own))) };
    for speed in SPEEDS.map(|share| maxf(share * mps, least)) {
        let need_m = minf(stop_m(spec, speed) + hull.girth, far_m);
        let runs_m = |line: Vector3, pad: f64| match bent(spec, hull, own, line, speed, pad) {
            Some(off) if dot(hull.bow, line) >= WIDEST_COS => hull.free_from_m(off, line, pad),
            _ => -1.0,
        };
        if runs_m(way, PAD_M) >= far_m {
            return fly(way, speed);
        }
        if let Some(line) = kept.filter(|line| dot(*line, way) > 0.0 && runs_m(*line, LEAST_PAD * PAD_M) >= need_m) {
            // Where it gets tight it edges off its line, or holds it: a swerve would take it nearer to others.
            let tight = runs_m(line, KEPT_PAD * PAD_M) < need_m;
            let mut near = CONES_DEG.into_iter().filter(|cone| tight && *cone <= EDGE_DEG).flat_map(|cone| round(line, cone, tie_hash));
            return fly(near.find(|near| runs_m(*near, KEPT_PAD * PAD_M) >= need_m).unwrap_or(line), speed);
        }
        for far_m in [far_m, need_m] {
            for pad in PADS.map(|share| share * PAD_M) {
                let cones = CONES_DEG.into_iter().filter(|cone| *cone <= WIDEST_DEG).flat_map(|cone| round(way, cone, tie_hash));
                if let Some(line) = std::iter::once(way).chain(cones).find(|line| hull.free_m(*line, pad) >= 0.5 * far_m && runs_m(*line, pad) >= far_m) {
                    return fly(line, speed);
                }
            }
        }
    }
    None
}

/// The bow and velocity of a hull that cannot brake to any purpose and finds no line to thread: the bend that keeps it off the rocks
/// longest, at the least speed it tries.
pub(super) fn longest(spec: &HelmSpec, hull: &Hull, own: Vector3, way: Vector3, mps: f64, kept: Option<Vector3>, tie_hash: i64) -> (Vector3, Vector3) {
    let own_mps = f64::from(length(own));
    let slow = SPEEDS[SPEEDS.len() - 1] * mps;
    let on = if own_mps > slow { normalized(own) } else { way };
    let cones = CONES_DEG.into_iter().flat_map(|cone| round(on, cone, tie_hash));
    let mut best = (f64::NEG_INFINITY, on);
    for line in kept.into_iter().chain([on, way]).chain(cones).filter(|line| dot(hull.bow, *line) >= WIDEST_COS) {
        let (off, met) = rolled(spec, hull, own, line, maxf(own_mps, slow), LEAST_PAD * PAD_M);
        let run_m = f64::from(length(off)) + if met { 0.0 } else { hull.free_from_m(off, line, LEAST_PAD * PAD_M) };
        // The line it flies already unless another is a good deal longer.
        let run_m = if best.0 == f64::NEG_INFINITY && kept.is_some() { 1.2 * run_m } else { run_m };
        if run_m > best.0 {
            best = (run_m, line);
        }
    }
    (best.1, scale(best.1, maxf(own_mps, slow) as f32))
}

// How far off its place the hull is once it flies along `line` at `mps`, its bow on it, having come from `own` without meeting a
// rock within `pad`; none when it meets one.
fn bent(spec: &HelmSpec, hull: &Hull, own: Vector3, line: Vector3, mps: f64, pad: f64) -> Option<Vector3> {
    let (off, met) = rolled(spec, hull, own, line, mps, pad);
    (!met).then_some(off)
}

// The same, and whether it met a rock: then `off` is where.
fn rolled(spec: &HelmSpec, hull: &Hull, own: Vector3, line: Vector3, mps: f64, pad: f64) -> (Vector3, bool) {
    let change = sub(scale(line, mps as f32), own);
    let ahead = f64::from(dot(change, line));
    let aside = sub(change, scale(line, ahead as f32));
    let (aside_mps, aside) = (f64::from(length(aside)), normalized(aside));
    let angle = between(hull.bow, line);
    let turns_s = maxf(turn_s(spec, angle), 1e-3);
    let at_rest = f64::from(length(own)) < REST_MPS;
    let push = SHARE * if ahead > 0.0 { spec.cap.a_main } else { spec.cap.a_retro };
    let slide = SHARE * maxf(minf(spec.cap.a_rcs_x, spec.cap.a_rcs_y), 1e-3);
    let whole_s = minf(maxf(turns_s, aside_mps / slide), MOST_S);
    // Fine enough for the slide and for what the bow sweeps while it turns.
    let steps = maxf(whole_s / STEP_S, whole_s / turns_s * angle / STEP_RAD).ceil() as i64;
    let step_s = whole_s / maxf(steps as f64, 1.0);
    let mut off = Vector3::ZERO;
    for k in 1..=steps {
        let t = k as f64 * step_s;
        let on_s = if at_rest { maxf(t - turns_s, 0.0) } else { t };
        let along = minf(push * on_s, ahead.abs()) * ahead.signum();
        let v = add(own, add(scale(aside, minf(slide * t, aside_mps) as f32), scale(line, along as f32)));
        off = add(off, scale(v, step_s as f32));
        let part = minf(t / turns_s, 1.0) as f32;
        let axis = normalized(add(scale(hull.bow, 1.0 - part), scale(line, part)));
        if !hull.clears(axis, off, pad) {
            return (off, true);
        }
    }
    (off, false)
}

#[cfg(test)]
mod tests;
