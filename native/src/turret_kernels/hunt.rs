//! What a warship's own turrets and battery look for by themselves: a ship ordered to hunt takes any hostile in reach, not only those
//! that attacked it, and its battery the shots on their way to its own hull. No engine type here but the maths builtins.
#![allow(clippy::too_many_arguments)]
use godot::builtin::Vector3;

use super::own_hull::{Volume, first_hit, line_blocked};
use super::{PickMount, usable_row};
use crate::grid_kernels::{find_near, interceptable, target_row};
use crate::intercept_kernels::{Incoming, gather, horizon_s};
use crate::kernels::contact::{Grid, Query};
use crate::relations::{HOSTILE, Relations};
use crate::round_pace::{mean_velocity, time_along};
use crate::rows::{Bolts, FLAG_DISABLED, FLAG_HULK, Rows};
use crate::stealth;
use crate::v3::{add, dist_sq, dot, normalized, scale, sub, xform};

// What ranks ahead of distance, in reaches squared: a target outside the arc, then one that cannot fight any more.
const ARC_PENALTY: f64 = 4.0;
const DISABLED_PENALTY: f64 = 16.0;

/// The nearest hostile within a turret's reach that its ship's own hull does not hide (a body id, 0 for none): inside its arc before
/// outside it, one that still fights before a wreck, never a harmless one or one the ship has no lock on.
pub fn pick<F: Fn(i64) -> i64>(
    rows: &Rows,
    row_of: &F,
    m: &PickMount,
    relations: &Relations,
    own_hull: &[Volume],
    grid: &Grid,
    query: &mut Query,
    found: &mut Vec<i32>,
) -> i64 {
    let Some(own) = usable_row(rows, row_of(m.body)) else {
        return 0;
    };
    let (basis, ship_at) = (&rows.bases[own], rows.positions[own]);
    let pivot = add(xform(basis, m.local), ship_at);
    let up = normalized(xform(basis, m.up));
    let from = add(pivot, scale(up, m.line_lift_m as f32));
    let reach_sq = m.reach_m * m.reach_m;
    find_near(rows, grid, query, m.body, pivot, m.reach_m, found);
    let (mut best, mut best_score) = (0, f64::INFINITY);
    for &c in found.iter() {
        let Some(j) = target_row(rows, i64::from(c)) else {
            continue;
        };
        let at = rows.positions[j];
        let d_sq = f64::from(dist_sq(at, pivot));
        if d_sq > reach_sq
            || relations.of(m.faction_ix, rows.faction_ix[j]) != HOSTILE
            || rows.spares(own, j)
            || !stealth::locks(rows, own, j)
        {
            continue;
        }
        let elevation = libm::asin(f64::from(dot(normalized(sub(at, pivot)), up)).clamp(-1.0, 1.0));
        let mut score = d_sq;
        if elevation < m.min_elevation {
            score += ARC_PENALTY * reach_sq;
        }
        if rows.flags[j] & (FLAG_DISABLED | FLAG_HULK) != 0 {
            score += DISABLED_PENALTY * reach_sq;
        }
        if score < best_score && !line_blocked(basis, ship_at, from, at, own_hull) {
            best_score = score;
            best = rows.body_ids[j];
        }
    }
    best
}

/// The hostile missiles and bolts within `reach_m` of a ship's battery at `pivot` whose path meets the ship on row `own`, whose hull is
/// `volumes`, in bolt order.
pub fn incoming(
    rows: &Rows,
    own: usize,
    volumes: &[Volume],
    bolts: &Bolts,
    faction: u32,
    relations: &Relations,
    pivot: Vector3,
    reach_m: f64,
    now_s: f64,
    out: &mut Vec<Incoming>,
) {
    gather(
        bolts,
        0..bolts.ids.len(),
        pivot,
        reach_m,
        |p| interceptable(bolts, p, faction, relations),
        |p| time_to_ship(rows, own, volumes, bolts, p, now_s),
        out,
    );
}

// How soon bolt `p`'s straight path meets the ship on row `own`, s; infinite when it does not.
fn time_to_ship(rows: &Rows, own: usize, volumes: &[Volume], bolts: &Bolts, p: usize, now_s: f64) -> f64 {
    let horizon = horizon_s(bolts, p, now_s);
    let start = bolts.positions[p];
    let relative = sub(mean_velocity(bolts, p, horizon), rows.velocities[own]);
    let end = add(start, scale(relative, horizon as f32));
    first_hit(&rows.bases[own], rows.positions[own], start, end, bolts.radii[p], volumes)
        .map_or(f64::INFINITY, |t| time_along(bolts, p, t, horizon))
}

#[cfg(test)]
mod tests;
