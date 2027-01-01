//! What a beam on a housing that turns only through an arc can be laid on (`gun_house`): a pod takes a target its arc brings its barrels
//! onto, with its own ship out of the way once it points there, and leaves the others to the pods that reach them. No engine type in this
//! file but the maths builtins.
use godot::builtin::{Basis, Vector3};

use super::{Beam, BeamWorld, Owner, own_hull_along};
use crate::capital_gun_arcs::Arc;
use crate::turret_kernels as tk;
use crate::v3::{add, length, scale, sub};

/// A housing's arc as its beams ask about it: where it stands on its ship, the axis it turns about, the middle of its arc, how low it
/// tilts (rad), and how far from there its beam leaves.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Pod {
    pub at: Vector3,
    pub axis: Vector3,
    pub zero: Vector3,
    pub arc: Arc,
    pub lowest: f64,
    pub far_m: f64,
}

/// Whether emitter `b` of a ship at `origin`, turned `basis`, can be laid on `at` (World). One that is on no such housing always can.
pub(super) fn reaches<F: Fn(i64) -> Option<usize>>(b: &Beam, owner: &Owner, world: &BeamWorld<'_, F>, basis: &Basis, origin: Vector3, at: Vector3) -> bool {
    let Some(pod) = &b.pod else {
        return true;
    };
    let f = tk::frame(basis, origin, pod.at, pod.axis, pod.zero);
    let to = sub(at, f.pivot);
    let d = f64::from(length(to));
    if d < 1.0 {
        return false;
    }
    let way = scale(to, (1.0 / d) as f32);
    pod.arc.bears(&f, way, pod.lowest, 0.0) && !own_hull_along(b, owner, world, add(f.pivot, scale(way, pod.far_m as f32)), way)
}
