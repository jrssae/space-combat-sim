//! Capital guns and the friends in their line (`friend_lane` holds the rule): the lines a gun asks about before it fires, and the
//! line to a target it might turn to instead.

use godot::builtin::Vector3;

use super::{GunWorld, Mount, aim_point, is_capital, target_velocity};
use crate::brain_maths::solve;
use crate::friend_lane::{FriendLane, PAST_M};
use crate::v3::{add, scale};

/// Whether gun `m` on ship row `r` must hold its shot at row `target` (none: it fires ahead at nothing), `range_m` away: a
/// friend would meet one of `bolts`, each where it leaves and how fast (World).
pub(super) fn waits<F: Fn(i64) -> Option<usize>>(
    m: &Mount,
    lane: &mut FriendLane,
    world: &GunWorld<'_, F>,
    r: usize,
    target: Option<usize>,
    range_m: f64,
    mut bolts: impl Iterator<Item = (Vector3, Vector3)>,
) -> bool {
    if !lane.on() {
        return false;
    }
    let flight_s = match target {
        // A big hull stops the bolt; past a small one a miss flies on.
        Some(j) => (range_m + if is_capital(world.rows, j) { 0.0 } else { PAST_M }) / m.spec.speed_mps,
        None => m.spec.range_m / m.spec.speed_mps,
    };
    let (sides, observer) = (world.sides(), world.rows.faction_ix[r]);
    let flight_s = flight_s.min(m.spec.lifetime_s);
    bolts.any(|(start, velocity)| lane.meets(&sides, observer, target, start, velocity, flight_s, m.spec.hit_radius_m))
}

/// Whether a friend is in the line gun `m` would fire down from `from` at `aim_local` on row `j`, laid on its lead.
pub(super) fn line_waits<F: Fn(i64) -> Option<usize>>(
    m: &Mount,
    lane: &mut FriendLane,
    world: &GunWorld<'_, F>,
    r: usize,
    from: Vector3,
    j: usize,
    aim_local: Vector3,
) -> bool {
    let (rows, spec) = (world.rows, &m.spec);
    let lead = solve(from, rows.velocities[r], aim_point(rows, j, aim_local), target_velocity(world, j), spec.speed_mps, spec.lifetime_s);
    let bolt = add(rows.velocities[r], scale(lead.aim_dir, spec.speed_mps as f32));
    lead.ok && waits(m, lane, world, r, Some(j), lead.t * spec.speed_mps, std::iter::once((from, bolt)))
}
