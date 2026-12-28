// Beams that burn a charge down instead of firing once a cycle: those on a pilot's trigger, and those that hold by themselves
// (`Beam::holds`). A full charge does one cycle's damage and fills up in the rest of the cycle, so neither lands more than a beam
// that fires once a cycle. Engine-free, as `beam_kernels`.
use godot::builtin::{Basis, Vector3};

use super::{Beam, BeamDraw, BeamHit, BeamWorld, FIRING, Owner, READY, TIMER_EPS, fire, bay_lane, own_hull_along};
use crate::v3::{normalized, xform};

/// How long a beam that holds burns on past its target before it goes off, s: the gaps of an open hull that swings through its line do
/// not cut it.
const GAP_S: f64 = 0.25;

/// One tick of an emitter on its pilot's trigger: switched on it burns its charge down, each tick on the first hull under its line, and
/// at the end of it goes off until it is switched on again; off, it fills up. It goes dark, its charge kept, while its own ship or a
/// craft on its way in or out of its bay is in its line.
#[allow(clippy::too_many_arguments)]
pub(super) fn by_trigger<F: Fn(i64) -> Option<usize>>(
    b: &mut Beam,
    i: usize,
    owner: &Owner,
    world: &BeamWorld<'_, F>,
    basis: &Basis,
    from: Vector3,
    dt: f64,
    hits: &mut Vec<BeamHit>,
    draws: &mut Vec<BeamDraw>,
) {
    if !b.trigger.is_some_and(|t| t.held) {
        b.phase = READY;
        fill(b, dt);
        return;
    }
    b.phase = FIRING;
    if own_hull_along(b, owner, world, from, normalized(xform(basis, b.aim))) || bay_lane::is_shut(b, owner, b.aim) {
        return;
    }
    if burn(b, i, owner, world, basis, from, dt, hits, draws) {
        b.switch(false);
    }
}

/// One tick of an emitter that holds: full and `on_line` (its line on its target, no friend in it) it lights, and burns until its
/// charge is used up or its target has left its line. Then it fills up, and lights again only once it is full: it loses nothing by the wait
/// and does not flicker along a hull's edge.
#[allow(clippy::too_many_arguments)]
pub(super) fn by_itself<F: Fn(i64) -> Option<usize>>(
    b: &mut Beam,
    i: usize,
    owner: &Owner,
    world: &BeamWorld<'_, F>,
    basis: &Basis,
    from: Vector3,
    dt: f64,
    on_line: bool,
    hits: &mut Vec<BeamHit>,
    draws: &mut Vec<BeamDraw>,
) {
    let clear = !own_hull_along(b, owner, world, from, normalized(xform(basis, b.aim)));
    if b.phase != FIRING && on_line && clear && b.charge >= 1.0 {
        b.phase = FIRING;
        b.missed_s = 0.0;
        b.wait.fired();
    }
    if b.phase == FIRING {
        b.missed_s = if on_line { 0.0 } else { b.missed_s + dt };
        if !clear || b.target == 0 || owner.fire.cease || b.missed_s > GAP_S {
            goes_off(b);
        }
    }
    if b.phase != FIRING {
        fill(b, dt);
    } else if burn(b, i, owner, world, basis, from, dt, hits, draws) {
        goes_off(b);
    }
}

/// An emitter that holds goes off and keeps the charge it has.
pub(super) fn goes_off(b: &mut Beam) {
    b.phase = READY;
    b.missed_s = 0.0;
}

// A tick's share of a full charge comes back.
fn fill(b: &mut Beam, dt: f64) {
    b.charge = (b.charge + dt * b.rate / b.spec.refill_s()).min(1.0);
}

// A tick of the beam on the first hull under its line, out of its charge; whether that is used up now.
#[allow(clippy::too_many_arguments)]
fn burn<F: Fn(i64) -> Option<usize>>(
    b: &mut Beam,
    i: usize,
    owner: &Owner,
    world: &BeamWorld<'_, F>,
    basis: &Basis,
    from: Vector3,
    dt: f64,
    hits: &mut Vec<BeamHit>,
    draws: &mut Vec<BeamDraw>,
) -> bool {
    let used = (dt / b.spec.burn_s()).min(b.charge);
    fire(b, i, owner, world, basis, from, b.spec.whole_damage() * used, hits, draws);
    b.charge -= used;
    let empty = b.charge <= TIMER_EPS;
    if empty {
        b.charge = 0.0;
    }
    empty
}
