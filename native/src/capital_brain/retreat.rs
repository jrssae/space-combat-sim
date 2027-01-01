//! A captain that breaks off runs before it jumps: its bow comes round off its enemies by the shortest turn, its engines on all the
//! while, until its jump point is open ahead of it. When it breaks off, and when it may open, is GDScript's (`CapitalRetreat`).
//!
//! - **Away.** Each hostile warship within `NEAR_M` counts by how near it is; away is from all of them together.
//! - **The slide.** Under way, off its enemies, the bow follows the way the ship flies.
//! - **The turn** ends `OFF_AWAY_RAD` short of straight away: a long hull turns slowly, and that is far enough round to open its point.
//! - **Beaten or disarmed.** A ship whose weapons against big ships are all gone breaks off too, and runs even with no way out.
//!
//! Engine-free (the guard in test_sim_core reads this file): plain rows and numbers in, plain numbers out. No randomness.
use godot::builtin::{Basis, Vector3};

use super::attitude::{nose, unit_or};
use super::{CapitalJob, CapitalSpec, Course, ROLE_AC, ROLE_DUAL, Status, Tuning, ignored, is_warship_row};
use crate::rows::{FLAG_DISABLED, FLAG_HULK, Rows};
use crate::v3::{add, col_a, cross, dot, length, length_squared, rotated, scale, sub};

/// Enemies further off than this are not run from, m.
const NEAR_M: f64 = 20000.0;
/// On its run into its own point it is told to fly this much faster than it does, m/s.
const RUN_AHEAD_MPS: f64 = 20.0;
/// Flying off at this speed its bow follows its way, m/s.
const UNDER_WAY_MPS: f64 = 25.0;
/// How far off straight away its bow may lie, rad (60 degrees).
const OFF_AWAY_RAD: f64 = 1.047_197_6;

/// The way from the hostile warships near row `r`, the nearest counting most, or none with none near.
pub fn away<F: Fn(i64) -> i64>(job: &CapitalJob, spec: &CapitalSpec, rows: &Rows, row_of: &F, r: usize) -> Option<Vector3> {
    let own_ix = rows.faction_ix[r];
    let mut sum = Vector3::ZERO;
    for j in 0..rows.positions.len() {
        if j == r || ignored(rows, j) || rows.is_part_of(j, spec.body) || !is_warship_row(rows, j) || !job.hostile(rows, own_ix, j) {
            continue;
        }
        if rows.flags[j] & (FLAG_DISABLED | FLAG_HULK) != 0 || row_of(rows.body_ids[j]) != j as i64 {
            continue; // a wreck shoots at nobody; a rotor's row stands in for its hull's
        }
        let off = sub(rows.positions[r], rows.positions[j]);
        let d = f64::from(length(off)).max(1.0);
        if d <= NEAR_M {
            sum = add(sum, scale(off, (1.0 / (d * d * d)) as f32));
        }
    }
    (f64::from(length_squared(sum)) > 0.0).then(|| unit_or(scale(sum, 1.0e12), Vector3::ZERO))
}

/// The course of a ship flying at `own_v` that runs at `run_mps`: the bow it has when that lies far enough round, else round to it by
/// the shortest turn; and once it moves off fast enough, its bow along the way it flies. Its side thrusters are far too weak to stop
/// a slide, and a ship that slides cannot go through a point ahead of its bow. With nobody to run from (`way` none) it keeps the speed it
/// has: its fighters may be docking.
pub fn course(way: Option<Vector3>, basis: &Basis, own_v: Vector3, rest: Vector3, run_mps: f64) -> Course {
    let bow = nose(basis);
    let v = sub(own_v, rest);
    let flies = unit_or(v, bow);
    let off = way.is_none_or(|way| f64::from(dot(flies, way)) >= libm::cos(OFF_AWAY_RAD));
    let heading = if off && f64::from(length(v)) >= UNDER_WAY_MPS { flies } else { way.map_or(bow, |way| turned(bow, way, col_a(basis))) };
    let velocity = if way.is_some() { add(rest, scale(heading, run_mps as f32)) } else { own_v };
    Course::bow(heading, velocity)
}

/// The course of a ship on its way through its own point, `dir` its way: its drive throws it forward meanwhile (`JumpRun`), so its own
/// engines stay open and never brake it.
pub fn through(dir: Vector3, own_v: Vector3, rest: Vector3, run_mps: f64) -> Course {
    let mps = run_mps.max(f64::from(dot(sub(own_v, rest), dir)) + RUN_AHEAD_MPS);
    Course::bow(dir, add(rest, scale(dir, mps as f32)))
}

// The heading nearest to `bow` within `OFF_AWAY_RAD` of `way`; round by `side` when the two are opposite.
fn turned(bow: Vector3, way: Vector3, side: Vector3) -> Vector3 {
    let cosine = f64::from(dot(bow, way)).clamp(-1.0, 1.0);
    if cosine >= libm::cos(OFF_AWAY_RAD) {
        return bow;
    }
    let mut axis = cross(way, bow);
    if length(axis) < 0.05 {
        axis = cross(way, side); // dead ahead of it: it turns about its own upright
    }
    rotated(way, unit_or(axis, Vector3::UP), OFF_AWAY_RAD as f32)
}

/// Whether `spec` was built with weapons against capitals, those that serve against fighters too among them, and has none left that
/// works and has something to fire.
pub fn disarmed(spec: &CapitalSpec) -> bool {
    let mut heavy = spec.mounts.iter().filter(|m| (m.role == ROLE_AC || m.role == ROLE_DUAL) && m.dps > 0.0).peekable();
    heavy.peek().is_some() && heavy.all(|m| !m.works || m.dry)
}
/// Whether a capital should withdraw (D12.10): hull under its share, reactor under its share, or every main engine lost.
pub fn withdraw_due(status: &Status, hull: f64, t: &Tuning) -> bool {
    (hull >= 0.0 && hull < t.withdraw_hull)
        || status.reactor < t.withdraw_reactor
        || (status.engines_total > 0 && status.engines_live == 0)
}

