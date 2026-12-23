//! Capital guns and launchers and the friends in their line (`friend_lane` holds the rule): the lines a mount asks about before it
//! fires by itself, and the line to a target it might turn to instead. A mount on its pilot's trigger never asks.

use godot::builtin::{Basis, Vector3};

use super::{CELL_CLEAR_M, GunWorld, Mount, Owner, aim_point, is_capital, launchers::way_out, target_velocity};
use crate::brain_maths::solve;
use crate::friend_lane::{Asker, FriendLane, PAST_M};
use crate::v3::{add, length, normalized, scale, sub, xform};
use crate::weapon_kernels::angle_to;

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
    let out = way_out(m, world, r, basis, pivot, j);
    let from = add(pivot, scale(out, (CELL_CLEAR_M + m.barrel_m) as f32));
    let to = rows.positions[j];
    let gap = f64::from(length(sub(to, from)));
    let turn_s = f64::from(angle_to(out, normalized(sub(to, from)))) / spec.turn_rad_s.max(1e-3);
    let turned = add(from, scale(out, (spec.speed_mps * turn_s).min(0.5 * gap) as f32));
    // It ends at a big hull's near side.
    let near = if is_capital(rows, j) { rows.radii[j] } else { 0.0 };
    let end = add(to, scale(normalized(sub(turned, to)), near.min(f64::from(length(sub(turned, to)))) as f32));
    let (sides, by) = (world.sides(), asker(owner, world, r, j));
    [(from, turned), (turned, end)].iter().any(|&(a, b)| lane.crosses(&sides, &by, a, b, spec.hit_radius_m))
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
