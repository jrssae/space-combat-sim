//! Beams on their pilot's trigger (`on_trigger`): all of a ship's go through the one point its beams share, as far ahead on the bow's
//! line as the selected target is away, or run parallel to the bow with none. One that cannot reach the point, or only through its own
//! ship's hull, stays parallel. One that swings (`Beam::swings`) turns on the target itself instead, wherever that lies inside its own arc.

use godot::builtin::{Basis, Vector3};

use super::{Beam, BeamWorld, Owner, hostile, own_hull_along, target_dir};
use crate::crossing_kernels::{self as cross_k, Aimed};
use crate::friend_lane::enters_body;
use crate::stealth;
use crate::v3::{add, dot, scale, sub, xform};

/// Where the beams on each ship's trigger meet this tick (`Owner::pilots`). A ship's emitters stand together in the list.
pub(super) fn aim<F: Fn(i64) -> Option<usize>>(beams: &[Beam], owners: &mut [Owner], owner_of: &[u32], world: &BeamWorld<'_, F>, dt: f64) {
    let mut last = 0;
    for (b, &of) in beams.iter().zip(owner_of) {
        let Some(t) = b.trigger.filter(|_| b.owner != last) else {
            continue;
        };
        last = b.owner;
        let (Some(owner), Ok(r)) = (owners.get_mut(of as usize), usize::try_from(world.owner_rows[of as usize])) else {
            continue; // out of the rows this tick: it holds its state
        };
        let all_round = b.swings && b.crossing.is_none(); // the sight stands on it astern too
        let to = selected(t.target, all_round, owner, world, r).map(|j| sub(world.rows.positions[j], world.rows.positions[r]));
        owner.pilots.step(to.map(|to| Aimed { body: t.target, to, velocity: Vector3::ZERO }), None, dt);
    }
}

/// The row of the body `target` its pilot has selected, if it may be aimed at: never its own, nor a hostile stealthy ship without a lock,
/// which the pilot shoots at by eye; and unless the beam reaches `all_round`, only one that lies ahead.
pub(super) fn selected<F: Fn(i64) -> Option<usize>>(target: i64, all_round: bool, owner: &Owner, world: &BeamWorld<'_, F>, r: usize) -> Option<usize> {
    let rows = world.rows;
    let j = (target != 0 && !owner.bodies.contains(&target)).then(|| (world.row_of)(target)).flatten()?;
    let bow = xform(&rows.bases[r], Vector3::new(0.0, 0.0, -1.0));
    let by_eye = hostile(world, rows.faction_ix[r], rows.seen_ix(j, rows.faction_ix[r])) && !stealth::locks(rows, r, j);
    (!by_eye && (all_round || dot(sub(rows.positions[j], rows.positions[r]), bow) > 0.0)).then_some(j)
}

/// The way (ship's frame, unit) emitter `b`, at `from` (World) on a ship turned `basis`, is to point; `aim`: the point of its target its
/// ship is told to hit.
pub(super) fn way<F: Fn(i64) -> Option<usize>>(
    b: &Beam,
    owner: &Owner,
    world: &BeamWorld<'_, F>,
    basis: &Basis,
    from: Vector3,
    aim: Option<Vector3>,
) -> Vector3 {
    let in_arc = |d: Vector3| b.crossing.is_some() || f64::from(dot(d, b.local_fwd)) >= b.arc_cos;
    let clear = |d: Vector3| {
        let to = add(from, scale(xform(basis, d), b.spec.range_m as f32));
        !owner.bodies.iter().any(|&body| enters_body(world.rows, body, (world.row_of)(body), from, to))
    };
    let ahead = cross_k::toward(b.local_at, None);
    let ahead = if in_arc(ahead) { ahead } else { b.local_fwd };
    if b.swings && b.crossing.is_none() {
        let at_it = target_dir(world, basis, from, b.target, aim);
        return at_it.filter(|&d| in_arc(d) && !own_hull_along(b, owner, world, from, xform(basis, d))).unwrap_or(ahead);
    }
    let through = owner.pilots.crosses_m().map(|m| cross_k::toward(b.local_at, Some(m)));
    through.filter(|&d| in_arc(d) && clear(d)).unwrap_or(ahead)
}
