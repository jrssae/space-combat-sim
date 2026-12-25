// The weapons' aim maths alone, for the tests that hold them to their recordings (`tests/fixtures/parity/`): the game's guns
// and launchers call `brain_maths` and `weapon_kernels` inside the core.
use godot::prelude::*;

use crate::{brain_maths, weapon_kernels as wk};

#[derive(GodotClass)]
#[class(init, base=RefCounted)]
struct ScsWeaponMaths {}

#[godot_api]
impl ScsWeaponMaths {
    /// `InterceptMath.solve`'s aim direction in x, y and z and 1 in w when a meeting exists (0 otherwise).
    #[func]
    fn solve_aim(
        shooter_pos: Vector3,
        shooter_vel: Vector3,
        target_pos: Vector3,
        target_vel: Vector3,
        bolt_speed: f64,
        max_time: f64,
    ) -> Vector4 {
        let lead = brain_maths::solve(shooter_pos, shooter_vel, target_pos, target_vel, bolt_speed, max_time);
        Vector4::new(lead.aim_dir.x, lead.aim_dir.y, lead.aim_dir.z, if lead.ok { 1.0 } else { 0.0 })
    }

    /// A gun's turn toward a wanted direction (`weapon_kernels::turned_toward`).
    #[func]
    fn turned_toward(from: Vector3, wanted: Vector3, max_angle: f64) -> Vector3 {
        wk::turned_toward(from, wanted, max_angle)
    }

    /// `Vector3.angle_to`, as the kernels compute it.
    #[func]
    fn angle_to(a: Vector3, b: Vector3) -> f64 {
        f64::from(wk::angle_to(a, b))
    }

    /// A missile's proportional navigation for one tick (`weapon_kernels::steer`).
    #[func]
    fn steer(
        position: Vector3,
        velocity: Vector3,
        target_position: Vector3,
        target_velocity: Vector3,
        nav_gain: f64,
        max_turn_rate: f64,
        delta: f64,
    ) -> Vector3 {
        wk::steer(position, velocity, target_position, target_velocity, nav_gain, max_turn_rate, delta)
    }
}
