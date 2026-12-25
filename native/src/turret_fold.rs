//! Turrets that lie folded on their hull until their ship is in a fight, and the beam that may share such a turret with its
//! interceptors. All of a ship's folding turrets rise together: as soon as one has a shot to stop or a target for its beam, or
//! the ship has a target of its own. They fire and turn only once up, and fold again after a quiet while, back at rest first.
//! The interceptors have the turret's aim whenever a shot comes in; between shots it follows its beam's target (`beam_kernels`
//! picks that one and fires the beam from where the barrel points). No engine type in this file but the maths builtins.
use godot::builtin::{Basis, Vector3};

use crate::capital_gun_arcs as arcs;
use crate::capital_gun_kernels::{GunWorld, Mount, Owner};
use crate::intercept_kernels::muzzle_point;
use crate::turret_kernels as tk;
use crate::v3::{add, dot, length, normalized, scale, sub};

/// A ship's turrets fold once nothing has called for them this long, s.
const FOLD_AFTER_S: f64 = 12.0;
/// A turret this near its rest may fold, rad.
const AT_REST_RAD: f64 = 1e-3;

/// One turret's folding, and its beam's part in the aim.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Fold {
    /// How long it takes to rise, s, and how far up it is, 0 (folded) to 1.
    pub rise_s: f64,
    pub up: f64,
    /// How long nothing has called for it, s.
    pub quiet_s: f64,
    /// The beam's muzzle in the frame that tilts, and the body the beam wants, 0 for none.
    pub beam: Vector3,
    pub lead: i64,
}

impl Fold {
    /// A folded turret that rises in `rise_s`, its beam leaving at `beam`.
    pub fn new(rise_s: f64, beam: Vector3) -> Fold {
        Fold { rise_s: rise_s.max(1e-3), up: 0.0, quiet_s: FOLD_AFTER_S, beam, lead: 0 }
    }
}

impl Mount {
    /// Whether it is up: a mount that never folds always is.
    pub fn is_up(&self) -> bool {
        self.fold.is_none_or(|f| f.up >= 1.0)
    }

    /// Where its beam leaves and which way it points, in its ship's frame.
    pub fn beam_line(&self) -> (Vector3, Vector3) {
        let f = tk::frame(&Basis::IDENTITY, Vector3::ZERO, self.local_at, self.axis, self.zero);
        let way = tk::direction_of(&f, self.azimuth, self.elevation);
        let at = muzzle_point(&f, self.azimuth, self.elevation, self.battery.trunnion, self.fold.map_or(Vector3::ZERO, |f| f.beam));
        (at, way)
    }
}

/// One tick of every folding turret, after the batteries chose their shots (`arc.want`) and before the mounts are laid.
pub fn step<F: Fn(i64) -> Option<usize>>(mounts: &mut [Mount], owners: &[Owner], owner_of: &[u32], world: &GunWorld<'_, F>, dt: f64) {
    let mut i = 0;
    while i < mounts.len() {
        // A ship's mounts stand together in the list.
        let o = owner_of[i];
        let end = i + owner_of[i..].iter().take_while(|&&k| k == o).count();
        let ship = &mut mounts[i..end];
        i = end;
        if ship.iter().all(|m| m.fold.is_none()) {
            continue;
        }
        let (Some(owner), Ok(r)) = (owners.get(o as usize), usize::try_from(world.owner_rows[o as usize])) else {
            continue; // out of the rows this tick: it holds its state
        };
        let called = owner.order != 0
            || ship.iter().any(|m| m.works && m.fold.is_some_and(|f| f.lead != 0 || m.arc.is_some_and(|a| a.want.is_some())));
        for m in ship.iter_mut().filter(|m| m.works && m.rate > 0.0) {
            turn_out(m, called, world, r, dt);
        }
    }
}

// One turret: up or down a step, and where its barrels want to be once it is up.
fn turn_out<F: Fn(i64) -> Option<usize>>(m: &mut Mount, called: bool, world: &GunWorld<'_, F>, r: usize, dt: f64) {
    let (Some(mut fold), Some(mut arc)) = (m.fold, m.arc) else {
        return;
    };
    fold.quiet_s = if called { 0.0 } else { fold.quiet_s + dt };
    let at_rest = arcs::between((m.azimuth, m.elevation), (arc.rest, arc.rest_tilt)) <= AT_REST_RAD;
    if fold.quiet_s < FOLD_AFTER_S {
        fold.up = (fold.up + dt / fold.rise_s).min(1.0);
    } else if at_rest {
        fold.up = (fold.up - dt / fold.rise_s).max(0.0);
    }
    if fold.up < 1.0 {
        arc.want = None;
    } else if arc.want.is_none() && fold.lead != 0 {
        arc.want = (world.row_of)(fold.lead).and_then(|j| beam_angles(m, &fold, world, r, j, dt));
    }
    (m.fold, m.arc) = (Some(fold), Some(arc));
}

// The angles that lay the beam on row `j` next tick; none for a target its arc does not reach. The beam runs beside the pin the
// gun tilts on, not through it, so the barrels point a little off the way from the pin to the target.
fn beam_angles<F: Fn(i64) -> Option<usize>>(m: &Mount, fold: &Fold, world: &GunWorld<'_, F>, r: usize, j: usize, dt: f64) -> Option<(f64, f64)> {
    let rows = world.rows;
    let f = tk::frame(&rows.bases[r], rows.positions[r], m.local_at, m.axis, m.zero);
    let moved = scale(sub(rows.velocities[j], rows.velocities[r]), dt as f32);
    let at = add(rows.positions[j], moved);
    let (azimuth, _) = tk::angles_of(&f, normalized(sub(at, f.pivot)));
    let pin = muzzle_point(&f, azimuth, 0.0, m.battery.trunnion, Vector3::ZERO);
    let to = sub(at, pin);
    let far = f64::from(length(to));
    if far < 1.0 {
        return None;
    }
    let lift = libm::asin((f64::from(dot(to, f.up)) / far).clamp(-1.0, 1.0));
    let beside = libm::asin((f64::from(fold.beam.y) / far).clamp(-1.0, 1.0));
    let want = lift - beside;
    m.arc.filter(|a| a.reaches(azimuth, want, m.min_elevation, arcs::LAID_RAD)).map(|_| (azimuth, want))
}

#[cfg(test)]
mod tests;
