//! The hit resolver's broad phase (`ScsHitSweep`): hulls in a grid of levels, projectiles swept over it.
use godot::builtin::Vector3;

use crate::rows::{Bolts, FLAG_RIGID, Rows};
use crate::v3::length;

/// The core's hull rows, then the rotating sections of the tier's capitals, as the hit resolver's spheres: `global_position +
/// velocity * (0.5 * delta)`, reach `bounding_radius + velocity.length() * delta * 0.5`, in GDScript's precision and order.
pub fn hull_spheres(
    rows: &Rows,
    hull_rows: &[u32],
    delta: f64,
    mids: &mut Vec<Vector3>,
    reach: &mut Vec<f64>,
) {
    mids.clear();
    reach.clear();
    let half = (0.5 * delta) as f32;
    let parts = (0..rows.far_parts.len()).map(|k| rows.part_index(k));
    for index in hull_rows.iter().copied().chain(parts) {
        let hull = rows.hull_at(index);
        let (at, v) = (hull.origin, hull.velocity);
        mids.push(Vector3::new(
            at.x + v.x * half,
            at.y + v.y * half,
            at.z + v.z * half,
        ));
        reach.push(hull.radius + f64::from(length(v)) * delta * 0.5);
    }
}

/// The core's bolts as the resolver's spheres: `start + last_step * 0.5`, reach `last_step.length() * 0.5 + hit_radius`.
pub fn bolt_spheres(bolts: &Bolts, mids: &mut Vec<Vector3>, reach: &mut Vec<f64>) {
    mids.clear();
    reach.clear();
    for i in 0..bolts.ids.len() {
        let step = bolts.last_steps[i];
        let end = bolts.positions[i];
        let start = Vector3::new(end.x - step.x, end.y - step.y, end.z - step.z);
        mids.push(Vector3::new(
            start.x + step.x * 0.5,
            start.y + step.y * 0.5,
            start.z + step.z * 0.5,
        ));
        reach.push(f64::from(length(step)) * 0.5 + bolts.radii[i]);
    }
}

/// The core's rigid hull rows as the ram resolver's moving spheres against the rocks: hull `k` (the k-th rigid row in
/// hull order) moves from its position to `position + velocity * delta`, and is `(start + end) * 0.5` with reach
/// `|end - start| * 0.5 + radius + margin`.
pub fn rigid_spheres(
    rows: &Rows,
    hull_rows: &[u32],
    delta: f64,
    margin_m: f64,
    mids: &mut Vec<Vector3>,
    reach: &mut Vec<f64>,
) {
    mids.clear();
    reach.clear();
    let dt = delta as f32;
    for &row in hull_rows {
        let j = row as usize;
        if rows.flags[j] & FLAG_RIGID == 0 {
            continue;
        }
        let start = rows.positions[j];
        let v = rows.velocities[j];
        let end = Vector3::new(start.x + v.x * dt, start.y + v.y * dt, start.z + v.z * dt);
        let sum = Vector3::new(start.x + end.x, start.y + end.y, start.z + end.z);
        mids.push(Vector3::new(sum.x * 0.5, sum.y * 0.5, sum.z * 0.5));
        let travel = Vector3::new(end.x - start.x, end.y - start.y, end.z - start.z);
        reach.push(f64::from(length(travel)) * 0.5 + rows.radii[j] + margin_m);
    }
}
