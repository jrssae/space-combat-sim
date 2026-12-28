// Guns and beams locked ahead whose shots cross on the ship's middle line at the target's range: the ship's helm aims them,
// and all a shot does of itself is turn side to side, about the ship's up axis, so its line meets the ship's middle plane
// (x = 0) as far ahead as the target. Its height never changes and the barrel does not move. The crossing comes no nearer than
// the ship's own hull allows (worked out when the hull is built), and with no target the line is exactly parallel to the bow.
// What a ship's pilot fires goes through one point on the bow's line instead, up and down too (`toward`, `pilots`), and so do the shots
// of a hull whose guns stand high over and far under its middle (`to_point`): kept level, they would pass over and under the target.
// Shared by the capital guns, near and far, and the beams. Engine-free (test_sim_core reads this file).
use godot::builtin::{Basis, Vector3};

use crate::v3::{add, normalized, scale, sub, xform, xform_inv};

/// What a mount that crosses ahead adds to it, from its hardpoint.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Crossing {
    /// The ship's nearest safe crossing, m ahead of its origin along the bow.
    pub nearest_m: f64,
    /// From one of its barrels to the next, in the ship's frame (zero: they share a muzzle).
    pub apart: Vector3,
    /// Its shots turn up and down too, onto the bow's own line.
    pub to_point: bool,
}

impl Crossing {
    /// Barrel `k` of `count`'s muzzle for a mount whose barrels' middle ends at `tip`, in the ship's frame.
    pub fn muzzle(&self, tip: Vector3, k: u32, count: u32) -> Vector3 {
        let off = (f64::from(k) - 0.5 * f64::from(count.max(1) - 1)) as f32;
        add(tip, scale(self.apart, off))
    }

    /// How far ahead the lines cross for a target at `at` (World; where it will be when the shot arrives): its distance along
    /// the bow of a ship at `origin` turned `basis`, never under the nearest safe crossing.
    pub fn range_m(&self, basis: &Basis, origin: Vector3, at: Vector3) -> f64 {
        (-f64::from(xform_inv(basis, sub(at, origin)).z)).max(self.nearest_m)
    }

    /// The shot's line in the World from a `muzzle` of a ship at `origin` turned `basis`: where it starts and its way (unit).
    pub fn line(&self, basis: &Basis, origin: Vector3, muzzle: Vector3, crossing_m: Option<f64>) -> (Vector3, Vector3) {
        let way = if self.to_point { toward(muzzle, crossing_m) } else { direction(muzzle, crossing_m) };
        (add(origin, xform(basis, muzzle)), normalized(xform(basis, way)))
    }

    /// The point beside `local` (ship's frame) that its guns pick and lead from, alike for all that cross together: on the ship's middle
    /// plane, or on the bow's line.
    pub fn beside(&self, local: Vector3) -> Vector3 {
        if self.to_point { Vector3::new(0.0, 0.0, local.z) } else { middle(local) }
    }
}

/// The way (ship's frame, unit) a shot leaves a `muzzle` to cross the middle plane `crossing_m` ahead of the ship's origin;
/// none: straight ahead.
pub fn direction(muzzle: Vector3, crossing_m: Option<f64>) -> Vector3 {
    let ahead = crossing_m.map_or(0.0, |c| c + f64::from(muzzle.z));
    if ahead <= 0.0 {
        return Vector3::new(0.0, 0.0, -1.0);
    }
    normalized(Vector3::new(-muzzle.x, 0.0, -ahead as f32))
}

/// The way (ship's frame, unit) from a `muzzle` through the point `ahead_m` ahead of the ship's origin on the bow's line; none, or a
/// point behind the muzzle: straight ahead.
pub fn toward(muzzle: Vector3, ahead_m: Option<f64>) -> Vector3 {
    let ahead = ahead_m.map_or(0.0, |m| m + f64::from(muzzle.z));
    if ahead <= 0.0 {
        return Vector3::new(0.0, 0.0, -1.0);
    }
    normalized(Vector3::new(-muzzle.x, -muzzle.y, -ahead as f32))
}

/// The point of the ship's middle plane beside `local` (ship's frame): a pair either side of it picks and leads alike from here.
pub fn middle(local: Vector3) -> Vector3 {
    Vector3::new(0.0, local.y, local.z)
}

mod pilots;
pub(crate) use pilots::{Aimed, Flown, PilotsCrossing};

#[cfg(test)]
mod tests;
