// The lane run for GDScript (M10-T115): the player's gate autopilot and the line-up's verdicts call the same kernel
// (`lane_run`) the brains' job flies a departing AI ship with. A ship's capability comes as
// [a_main, a_retro, a_rcs.x, a_rcs.y, rate.x, rate.y, rate.z]; a command goes back as the row command's ten numbers.
// gdext's class derive writes `base: base` in the code it generates for this module.
#![allow(clippy::redundant_field_names)]
use godot::prelude::*;

use crate::brain_maths::{Capability, FlightCmd};
use crate::lane_run::{self as lr, Lane, Mouth, V2};

/// Static calls only: the lane run's maths.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct ScsLaneRun {
    base: Base<RefCounted>,
}

/// A capability from its packed numbers (missing ones as a still hull's).
pub fn capability(p: &PackedFloat64Array) -> Capability {
    let s = p.as_slice();
    let at = |i: usize, d: f64| s.get(i).copied().unwrap_or(d);
    Capability {
        a_main: at(0, 0.01),
        a_retro: at(1, 0.01),
        a_rcs_x: at(2, 0.01),
        a_rcs_y: at(3, 0.01),
        rate_max: Vector3::new(at(4, 0.01) as f32, at(5, 0.01) as f32, at(6, 0.01) as f32),
        alpha_max: Vector3::new(1.0, 1.0, 1.0),
    }
}

/// The row command's ten numbers of `cmd`.
pub fn packed(cmd: &FlightCmd) -> PackedFloat64Array {
    PackedFloat64Array::from(
        &[
            cmd.main_left,
            cmd.main_right,
            cmd.retro_left,
            cmd.retro_right,
            f64::from(cmd.strafe_x),
            f64::from(cmd.strafe_y),
            f64::from(cmd.rot.x),
            f64::from(cmd.rot.y),
            f64::from(cmd.rot.z),
            f64::from(u8::from(cmd.brake)),
        ][..],
    )
}

fn v2(v: Vector2) -> V2 {
    V2::new(v.x, v.y)
}

fn mouth(semi: Vector2) -> Mouth {
    Mouth { semi: v2(semi) }
}

#[godot_api]
impl ScsLaneRun {
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn follow_axis(
        position: Vector3,
        velocity: Vector3,
        basis: Basis,
        centre: Vector3,
        axis: Vector3,
        up: Vector3,
        speed: f64,
        cap: PackedFloat64Array,
        reverse: bool,
    ) -> PackedFloat64Array {
        packed(&lr::follow_axis(position, velocity, &basis, centre, axis, up, speed, &capability(&cap), reverse))
    }

    #[func]
    #[allow(clippy::too_many_arguments)]
    fn run_in(
        position: Vector3,
        velocity: Vector3,
        basis: Basis,
        centre: Vector3,
        axis: Vector3,
        up: Vector3,
        open_in_s: f64,
        cap: PackedFloat64Array,
        reverse: bool,
    ) -> PackedFloat64Array {
        packed(&lr::run_in(position, velocity, &basis, centre, axis, up, open_in_s, &capability(&cap), reverse))
    }

    #[func]
    fn line_up(position: Vector3, velocity: Vector3, basis: Basis, target: Vector3, cap: PackedFloat64Array, arrive_mps: f64) -> PackedFloat64Array {
        packed(&lr::line_up(position, velocity, &basis, target, &capability(&cap), arrive_mps))
    }

    #[func]
    fn fly_at(velocity: Vector3, v_des: Vector3, basis: Basis, cap: PackedFloat64Array, all_axes: bool, course: Vector3) -> PackedFloat64Array {
        packed(&lr::fly_at(velocity, v_des, &basis, &capability(&cap), all_axes, course))
    }

    #[func]
    fn hold(position: Vector3, velocity: Vector3, basis: Basis, at: Vector3, facing: Vector3, cap: PackedFloat64Array) -> PackedFloat64Array {
        packed(&lr::hold(position, velocity, &basis, at, facing, &capability(&cap)))
    }

    /// `GateLineUp.command`: the line-up of a ship not yet latched (`gate_basis` orthonormal; `velocity` World, against
    /// the gate's rest).
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn gate_command(
        gate_basis: Basis,
        local: Vector3,
        velocity: Vector3,
        basis: Basis,
        lane: Vector2,
        run_in_mps: f64,
        semi: Vector2,
        cap: PackedFloat64Array,
        reverse: bool,
    ) -> PackedFloat64Array {
        let l = Lane {
            gate_basis,
            mouth: mouth(semi),
            lane: v2(lane),
            speed_mps: run_in_mps,
            open_in_s: f64::INFINITY,
            hold_short: false,
            paced: false,
            reverse,
            latched: false,
        };
        packed(&lr::lane_command(&l, local, Vector3::ZERO, Vector3::ZERO, velocity, &basis, &capability(&cap)))
    }

    /// `GateLineUp.run_in_command`.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn gate_run_in(
        centre: Vector3,
        axis: Vector3,
        local: Vector3,
        position: Vector3,
        basis: Basis,
        velocity: Vector3,
        speed: f64,
        open_in_s: f64,
        hold_short: bool,
        cap: PackedFloat64Array,
        paced: bool,
        reverse: bool,
    ) -> PackedFloat64Array {
        let l = Lane {
            gate_basis: Basis::IDENTITY,
            mouth: mouth(Vector2::ONE),
            lane: V2::default(),
            speed_mps: speed,
            open_in_s,
            hold_short,
            paced,
            reverse,
            latched: true,
        };
        packed(&lr::gate_run_in(&l, centre, axis, local, position, &basis, velocity, &capability(&cap)))
    }

    #[func]
    fn line_up_velocity(local: Vector3, local_velocity: Vector3, lane: Vector2, run_in_mps: f64, semi: Vector2, cap: PackedFloat64Array) -> Vector3 {
        lr::line_up_velocity(local, local_velocity, v2(lane), run_in_mps, &mouth(semi), &capability(&cap))
    }

    #[func]
    fn line_up_target_of(local: Vector3, lane: Vector2) -> Vector3 {
        lr::line_up_target_of(local, v2(lane))
    }

    #[func]
    fn flows_in(local: Vector3, local_velocity: Vector3, lane: Vector2, semi: Vector2) -> bool {
        lr::flows_in(local, local_velocity, v2(lane), &mouth(semi))
    }

    #[func]
    fn arrival_mps(local: Vector3, target: Vector3, run_in_mps: f64, across_cap_mps: f64) -> f64 {
        lr::arrival_mps(local, target, run_in_mps, across_cap_mps)
    }

    #[func]
    fn mouth_brake_mps(semi: Vector2, lane: Vector2, cap: PackedFloat64Array) -> f64 {
        lr::mouth_brake_mps(&mouth(semi), v2(lane), &capability(&cap))
    }

    #[func]
    fn stop_speed_mps(distance_m: f64, cap: PackedFloat64Array) -> f64 {
        lr::stop_speed_mps(distance_m, &capability(&cap))
    }

    #[func]
    fn run_in_cap_mps(to_plane_m: f64, angle_rad: f64, cap: PackedFloat64Array) -> f64 {
        lr::run_in_cap_mps(to_plane_m, angle_rad, &capability(&cap))
    }

    #[func]
    fn onto_lane_cap_mps(to_plane_m: f64, lateral_m: f64, cap: PackedFloat64Array) -> f64 {
        lr::onto_lane_cap_mps(to_plane_m, lateral_m, &capability(&cap))
    }

    #[func]
    fn lateral_pull(lateral: Vector3, cap: PackedFloat64Array) -> Vector3 {
        if cap.is_empty() {
            return lr::lateral_pull(lateral, None);
        }
        lr::lateral_pull(lateral, Some(&capability(&cap)))
    }

    #[func]
    fn turn_s(angle_rad: f64, cap: PackedFloat64Array) -> f64 {
        lr::turn_s(angle_rad, &capability(&cap))
    }
}
