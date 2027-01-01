//! Capital guns and launchers and the friends in their line (`friend_lane` holds the rule): the lines a mount asks about before it
//! fires by itself, and the line to a target it might turn to instead. A mount on its pilot's trigger never asks.

use godot::builtin::{Basis, Vector3};

use super::{CELL_CLEAR_M, GunWorld, Mount, Owner, aim_point, is_capital, launchers::{mouth, way_out}, target_velocity};
use crate::brain_maths::solve;
use crate::friend_lane::{Asker, FriendLane, PAST_M};
use crate::round_pace::Pace;
use crate::station_target::{place, span_m};
use crate::v3::{add, length, normalized, scale, sub, xform};
use crate::weapon_kernels::{angle_to, turned_toward};

/// The bend of a round that speeds up is asked for friends in straight pieces this long, s, at most so many.
const PIECE_S: f64 = 0.25;
const MOST_PIECES: usize = 60;

fn asker<'a, F: Fn(i64) -> Option<usize>>(owner: &'a Owner, world: &GunWorld<'_, F>, r: usize, target: usize) -> Asker<'a> {
    Asker { faction: world.rows.faction_ix[r], own: &owner.bodies, target: Some(target) }
}

/// Whether gun `m` of `owner` on ship row `r` must hold its shot at row `j`, `range_m` away: a friend would meet one of `bolts`,
/// each where it leaves and how fast (World).
#[allow(clippy::too_many_arguments)]
pub(super) fn waits<F: Fn(i64) -> Option<usize>>(
    m: &Mount,
    lane: &mut FriendLane,
    owner: &Owner,
    world: &GunWorld<'_, F>,
    r: usize,
    j: usize,
    range_m: f64,
    mut bolts: impl Iterator<Item = (Vector3, Vector3)>,
) -> bool {
    if !lane.on() {
        return false;
    }
    // A big hull stops the bolt; past a small one a miss flies on.
    let way_m = range_m + if is_capital(world.rows, j) { 0.0 } else { PAST_M };
    let flight_s = (way_m / m.spec.speed_mps).min(m.spec.lifetime_s);
    let (sides, by) = (world.sides(), asker(owner, world, r, j));
    bolts.any(|(start, velocity)| lane.meets(&sides, &by, start, velocity, flight_s, m.spec.hit_radius_m))
}

/// Whether launcher `m` at `pivot` must hold its launch at row `j`: a friend stands, as the round leaves, in its way out while it
/// turns or on the line from there to the target.
#[allow(clippy::too_many_arguments)]
pub(super) fn launch_waits<F: Fn(i64) -> Option<usize>>(
    m: &Mount,
    lane: &mut FriendLane,
    owner: &Owner,
    world: &GunWorld<'_, F>,
    r: usize,
    basis: &Basis,
    pivot: Vector3,
    j: usize,
) -> bool {
    if !lane.on() {
        return false;
    }
    let (rows, spec) = (world.rows, &m.spec);
    let out = way_out(m, owner, world, r, basis, pivot, j);
    let from = add(mouth(m, basis, pivot), scale(out, (CELL_CLEAR_M + m.barrel_m) as f32));
    let to = place(rows, j, owner.order_aim);
    let gap = f64::from(length(sub(to, from)));
    // It ends at a big hull's near side.
    let near = if is_capital(rows, j) { span_m(rows, j) } else { 0.0 };
    let (sides, by) = (world.sides(), asker(owner, world, r, j));
    let mut crosses = |a: Vector3, b: Vector3| lane.crosses(&sides, &by, a, b, spec.hit_radius_m);
    let turned = if spec.speed_up.is_some() {
        match along_turn(&spec.pace(), spec.straight_m(Some(gap)), from, out, to, near, &mut crosses) {
            Some(at) => at,
            None => return true,
        }
    } else {
        let turn_s = f64::from(angle_to(out, normalized(sub(to, from)))) / spec.turn_rad_s.max(1e-3);
        let turned = add(from, scale(out, (spec.speed_mps * turn_s).min(0.5 * gap) as f32));
        if crosses(from, turned) {
            return true;
        }
        turned
    };
    crosses(turned, add(to, scale(normalized(sub(turned, to)), near.min(f64::from(length(sub(turned, to)))) as f32)))
}

// The way a round that speeds up flies from `from`, straight along `out` for `straight_m` and then bending, until it faces `to` or is
// within `near` of it, asked for friends piece by piece (`crosses`): where it ends, `None` when a friend is on it.
#[allow(clippy::too_many_arguments)]
fn along_turn(pace: &Pace, straight_m: f64, from: Vector3, out: Vector3, to: Vector3, near: f64, mut crosses: impl FnMut(Vector3, Vector3) -> bool) -> Option<Vector3> {
    let (mut at, mut way, mut age_s) = (from, out, 0.0);
    for _ in 0..MOST_PIECES {
        let line = sub(to, at);
        let wish = normalized(line);
        let left = straight_m - pace.flown_m(age_s);
        let straight = left > 1e-3;
        if !straight && way == wish || f64::from(length(line)) <= near {
            break;
        }
        // The straight way out ends on its own piece, however short.
        let whole = pace.flown_m(age_s + PIECE_S) - pace.flown_m(age_s);
        let piece_s = if straight { PIECE_S * (left / whole).min(1.0) } else { PIECE_S };
        // Turned half the piece's turn before its straight and half after: the chord of its arc.
        let half = if straight { 0.0 } else { 0.5 * piece_s * pace.turn_at(age_s + 0.5 * piece_s) };
        way = turned_toward(way, wish, half);
        let next = add(at, scale(way, (pace.flown_m(age_s + piece_s) - pace.flown_m(age_s)) as f32));
        way = turned_toward(way, wish, half);
        if crosses(at, next) {
            return None;
        }
        at = next;
        age_s += piece_s;
    }
    Some(at)
}

/// Whether a friend is in the way of mount `m` at `pivot` to row `j`, aimed at `aim_local` on it: down the line a gun would fire from
/// `from`, laid on its lead, or a launcher's.
#[allow(clippy::too_many_arguments)]
pub(super) fn line_waits<F: Fn(i64) -> Option<usize>>(
    m: &Mount,
    lane: &mut FriendLane,
    owner: &Owner,
    world: &GunWorld<'_, F>,
    r: usize,
    basis: &Basis,
    from: Vector3,
    j: usize,
    aim_local: Vector3,
) -> bool {
    let (rows, spec) = (world.rows, &m.spec);
    if spec.launcher {
        return launch_waits(m, lane, owner, world, r, basis, add(rows.positions[r], xform(basis, m.local_at)), j);
    }
    let lead = solve(from, rows.velocities[r], aim_point(rows, j, aim_local), target_velocity(world, j), spec.speed_mps, spec.lifetime_s);
    let bolt = add(rows.velocities[r], scale(lead.aim_dir, spec.speed_mps as f32));
    lead.ok && waits(m, lane, owner, world, r, j, lead.t * spec.speed_mps, std::iter::once((from, bolt)))
}
