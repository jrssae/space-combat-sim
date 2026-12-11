//! The attack's slashing pass (`AttackSlash`): run past the target firing, extend and turn back.
use godot::builtin::Vector3;

use crate::brain_maths::{self, FlightCmd};
use crate::v3::{
    add, clampf, col_b, cross, div_s, dot, length, length_squared, maxf, minf, normalized, rad_to_deg, scale, sub,
};

use super::steer::{Wish, aim_offset, lane_clear, seek_velocity};
use super::tick::{Percept, Tick};
use super::{Ship, Tactics};

pub(super) struct SlashState {
    pub(super) tactics: Tactics,
    pub(super) state: u8,
    pub(super) state_time_s: f64,
    pub(super) firing: bool,
    pub(super) in_gate: bool,
    lead_error_deg: f64,
    pub(super) time_on_target_s: f64,
    pub(super) passes: i64,
    pub(super) pass_offset_m: f64,
    pub(super) aim_offset_rad: (f32, f32),
    pub(super) last_range_m: f64,
    last_lead_dir: Vector3,
}

impl SlashState {
    pub(super) const PASS: u8 = 0;
    const TURN: u8 = 1;
    const CHASE: u8 = 2;
    pub(super) const STATE_NAMES: [&'static str; 3] = ["pass", "turn", "chase"];
    pub(super) const PASS_OFFSET_M: f64 = 200.0;
    pub(super) const CLOSE_PASS_OFFSET_M: f64 = 100.0;
    const CHASE_RANGE_M: f64 = 500.0;
    const CHASE_CLOSING_MPS: f64 = 60.0;
    const CHASE_OPENING_MPS: f64 = 30.0;
    const CHASE_GAIN: f64 = 0.1;
    const LOST_RANGE_FACTOR: f64 = 1.5;
    const ON_TARGET_DEG: f64 = 10.0;

    pub(super) fn new(tactics: Tactics) -> Self {
        SlashState {
            tactics,
            state: Self::PASS,
            state_time_s: 0.0,
            firing: false,
            in_gate: false,
            lead_error_deg: 0.0,
            time_on_target_s: 0.0,
            passes: 0,
            pass_offset_m: Self::PASS_OFFSET_M,
            aim_offset_rad: (0.0, 0.0),
            last_range_m: f64::INFINITY,
            last_lead_dir: Vector3::ZERO,
        }
    }

    pub(super) fn reset(&mut self) {
        self.state = Self::PASS;
        self.state_time_s = 0.0;
        self.firing = false;
        self.in_gate = false;
        self.time_on_target_s = 0.0;
        self.passes = 0;
        self.last_range_m = f64::INFINITY;
        self.last_lead_dir = Vector3::ZERO;
    }

    pub(super) fn restart(&mut self) {
        self.enter(Self::PASS);
        self.last_range_m = f64::INFINITY;
        self.last_lead_dir = Vector3::ZERO;
        self.firing = false;
    }

    fn enter(&mut self, next: u8) {
        self.state = next;
        self.state_time_s = 0.0;
    }

    // `AttackSlash.engage`. Returns whether the trigger is held.
    #[allow(clippy::too_many_arguments)]
    pub(super) fn engage(
        &mut self,
        tick: &Tick,
        ship: &Ship,
        target_id: i64,
        target_position: Vector3,
        target_velocity: Vector3,
        surface_m: f64,
        dt: f64,
        cmd: &mut FlightCmd,
        wish: &mut Wish,
    ) -> bool {
        let p = &tick.p;
        self.firing = false;
        self.in_gate = false;
        let los = sub(target_position, p.position);
        let range_m = f64::from(length(los));
        if range_m < 1e-3 {
            return false;
        }
        // The pass's ranges and miss gate to a big hull's skin; centre to centre for every other target.
        let (gap_m, miss_m) = if surface_m > 0.0 {
            (maxf(range_m - surface_m, 1.0), self.tactics.fire_miss_m + 0.5 * surface_m)
        } else {
            (range_m, self.tactics.fire_miss_m)
        };
        let los_dir = div_s(los, range_m as f32);
        self.state_time_s += dt;
        let lead = brain_maths::solve(
            add(p.position, p.muzzle_offset),
            p.velocity,
            target_position,
            target_velocity,
            ship.muzzle_speed_mps,
            ship.weapon_lifetime_s,
        );
        let mut lead_dir = if lead.ok { lead.aim_dir } else { los_dir };
        if self.aim_offset_rad != (0.0, 0.0) {
            lead_dir = aim_offset(lead_dir, self.aim_offset_rad);
        }
        self.lead_error_deg = rad_to_deg(brain_maths::angle_to(&p.basis, lead_dir));
        let mut lead_omega = Vector3::ZERO;
        if self.last_lead_dir != Vector3::ZERO && dt > 0.0 {
            lead_omega = div_s(cross(self.last_lead_dir, lead_dir), dt as f32);
        }
        self.last_lead_dir = lead_dir;
        let t = self.tactics;
        let cone_deg = minf(
            t.fire_cone_deg,
            rad_to_deg(libm::atan(miss_m / gap_m)),
        );
        self.in_gate = gap_m < t.fire_range_m && self.lead_error_deg < cone_deg;
        if self.in_gate {
            self.time_on_target_s += dt;
        }
        let opening = range_m > self.last_range_m;
        let closing_rate = -f64::from(dot(sub(target_velocity, p.velocity), los_dir));
        self.last_range_m = range_m;
        let mut v_des: Vector3;
        let mut face_dir = lead_dir;
        let mut tracking = true;
        let mut all_axes = false;
        let mut cap = t.max_speed_mps;
        match self.state {
            Self::PASS => {
                if opening && gap_m < t.fire_range_m {
                    self.passes += 1;
                    self.enter(Self::TURN);
                }
            }
            Self::TURN => {
                if self.lead_error_deg < Self::ON_TARGET_DEG && closing_rate > 0.0 {
                    self.enter(Self::CHASE);
                }
            }
            _ => {
                if gap_m > t.fire_range_m * Self::LOST_RANGE_FACTOR {
                    self.enter(Self::PASS);
                }
            }
        }
        match self.state {
            Self::PASS => {
                v_des = add(
                    target_velocity,
                    scale(
                        self.pass_dir(p, target_velocity, los, los_dir),
                        t.closing_far_mps as f32,
                    ),
                );
                cap = maxf(cap, f64::from(length(target_velocity))) + t.closing_far_mps;
                let dv = sub(v_des, p.velocity);
                if f64::from(length(dv)) >= t.face_lead_delta_v_mps && gap_m >= t.fire_range_m {
                    face_dir = normalized(dv);
                    tracking = false;
                }
            }
            Self::TURN => {
                v_des = add(
                    target_velocity,
                    scale(los_dir, Self::CHASE_CLOSING_MPS as f32),
                );
                cap = maxf(cap, f64::from(length(target_velocity))) + Self::CHASE_CLOSING_MPS;
                all_axes = true;
            }
            _ => {
                let closure = clampf(
                    (gap_m - Self::CHASE_RANGE_M) * Self::CHASE_GAIN,
                    -Self::CHASE_OPENING_MPS,
                    Self::CHASE_CLOSING_MPS,
                );
                v_des = add(target_velocity, scale(los_dir, closure as f32));
                cap = maxf(cap, f64::from(length(target_velocity))) + Self::CHASE_CLOSING_MPS;
                all_axes = true;
            }
        }
        if t.max_speed_mps > 0.0 && f64::from(length(v_des)) > cap {
            v_des = scale(normalized(v_des), cap as f32);
        }
        self.firing = self.in_gate && lane_clear(tick, range_m, target_id);
        cmd.rot = if tracking {
            brain_maths::face_tracking(
                &p.basis,
                face_dir,
                lead_omega,
                ship.capability.rate_max,
                brain_maths::K_FACE,
            )
        } else {
            brain_maths::face(
                &p.basis,
                face_dir,
                ship.capability.rate_max,
                brain_maths::K_FACE,
            )
        };
        seek_velocity(cmd, p, &ship.capability, v_des, all_axes, wish);
        self.firing
    }

    // `AttackSlash._pass_dir`: a course by the target on the side the ship is already moving to.
    fn pass_dir(
        &self,
        p: &Percept,
        target_velocity: Vector3,
        los: Vector3,
        los_dir: Vector3,
    ) -> Vector3 {
        let rel_v = sub(p.velocity, target_velocity);
        let mut side = sub(rel_v, scale(los_dir, dot(rel_v, los_dir)));
        if f64::from(length_squared(side)) < 1.0 {
            let up = col_b(&p.basis);
            side = sub(up, scale(los_dir, dot(up, los_dir)));
        }
        if f64::from(length_squared(side)) < 1e-6 {
            return los_dir;
        }
        normalized(add(los, scale(normalized(side), self.pass_offset_m as f32)))
    }
}
