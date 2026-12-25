//! The aim and guidance maths the capitals' guns and launchers share (docs/architecture.md 17.13): a limited turn, the angle
//! between two directions and a missile's proportional navigation, with no engine type in this file. Each keeps the engine's
//! order of operations in 32-bit vectors and 64-bit scalars, and `tests/fixtures/parity/` holds what they give
//! (`weapon_maths.rs` is how the tests reach them). `test_sim_core` reads this file and fails on any engine type.
use godot::builtin::Vector3;

use crate::v3::{add, cross, div_s, dot, length, length_squared, normalized, scale, sub};

/// Proportional navigation (the GDScript missile `steer` it replaced is recorded in
/// `tests/fixtures/parity/missile_kernel.json`) for one tick, the velocity turned toward `nav_gain` times the line of
/// sight's turn by at most `max_turn_rate`, at the same speed; straight on once the target is behind or on top of it.
pub fn steer(
    position: Vector3,
    velocity: Vector3,
    target_position: Vector3,
    target_velocity: Vector3,
    nav_gain: f64,
    max_turn_rate: f64,
    delta: f64,
) -> Vector3 {
    let speed = f64::from(length(velocity));
    let line = sub(target_position, position);
    let range_sq = f64::from(length_squared(line));
    if speed < 1e-6 || range_sq < 1e-6 {
        return velocity;
    }
    let closing = sub(target_velocity, velocity);
    if f64::from(dot(line, closing)) >= 0.0 {
        return velocity;
    }
    let line_turn = div_s(cross(line, closing), range_sq as f32);
    let wanted = add(
        velocity,
        scale(
            scale(cross(line_turn, velocity), nav_gain as f32),
            delta as f32,
        ),
    );
    if f64::from(length_squared(wanted)) < 1e-12 {
        return velocity;
    }
    let turned = turned_toward(
        div_s(velocity, speed as f32),
        normalized(wanted),
        max_turn_rate * delta,
    );
    scale(turned, speed as f32)
}

/// The gun's turn (the GDScript turret `turned_toward` it replaced is recorded in
/// `tests/fixtures/parity/turret_kernel.json`): `from` turned toward `wanted` by at most `max_angle`, both unit vectors.
pub fn turned_toward(from: Vector3, wanted: Vector3, max_angle: f64) -> Vector3 {
    let angle = f64::from(angle_to(from, wanted));
    if angle <= max_angle {
        return wanted;
    }
    let mut turn_axis = cross(from, wanted);
    if f64::from(length_squared(turn_axis)) < 1e-12 {
        let up = Vector3::new(0.0, 1.0, 0.0);
        let other = if f64::from(dot(from, up)).abs() < 0.9 {
            up
        } else {
            Vector3::new(1.0, 0.0, 0.0)
        };
        turn_axis = cross(from, other);
    }
    normalized(rotated(from, normalized(turn_axis), max_angle as f32))
}

/// `Vector3.angle_to`, in 32 bits as the engine computes it.
pub fn angle_to(a: Vector3, b: Vector3) -> f32 {
    libm::atan2f(length(cross(a, b)), dot(a, b))
}

// `Vector3.rotated(axis, angle)`: the engine's axis-angle basis applied to `v`, in 32 bits.
fn rotated(v: Vector3, axis: Vector3, angle: f32) -> Vector3 {
    let (x, y, z) = (axis.x, axis.y, axis.z);
    let sq = Vector3::new(x * x, y * y, z * z);
    let cosine = libm::cosf(angle);
    let r00 = sq.x + cosine * (1.0 - sq.x);
    let r11 = sq.y + cosine * (1.0 - sq.y);
    let r22 = sq.z + cosine * (1.0 - sq.z);
    let sine = libm::sinf(angle);
    let t = 1.0 - cosine;
    let (xyzt, zyxs) = (x * y * t, z * sine);
    let (r01, r10) = (xyzt - zyxs, xyzt + zyxs);
    let (xyzt, zyxs) = (x * z * t, y * sine);
    let (r02, r20) = (xyzt + zyxs, xyzt - zyxs);
    let (xyzt, zyxs) = (y * z * t, x * sine);
    let (r12, r21) = (xyzt - zyxs, xyzt + zyxs);
    Vector3::new(
        dot(Vector3::new(r00, r01, r02), v),
        dot(Vector3::new(r10, r11, r12), v),
        dot(Vector3::new(r20, r21, r22), v),
    )
}
