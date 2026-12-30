//! The attack's gun run (`AttackBrain`): close, fire within the cone and break away.
use godot::builtin::Vector3;

use crate::brain_maths::{self, FlightCmd, Pcg};
use crate::surface;
use crate::v3::{RIGHT, UP, add, cross, div_s, dot, length, maxf, minf, normalized, rad_to_deg, scale, sub};

use super::steer::{Wish, aim_offset, lane_clear, seek_velocity};
use super::tick::Tick;
use super::{Ship, Tactics};

pub(super) struct AttackBrainState {
    pub(super) tactics: Tactics,
    pub(super) state: u8,
    pub(super) state_time_s: f64,
    pub(super) on_target_s: f64,
    pub(super) firing: bool,
    lead_error_deg: f64,
    pub(super) aim_offset_rad: (f32, f32),
    seed: i64,
    side: f64,
    rng: Pcg,
    pub(super) last_range_m: f64,
    /// The row of the big hull the run is on: any shot that strikes it is worth firing, not only one at the point aimed at.
    pub(super) hull_row: Option<usize>,
}

impl AttackBrainState {
    pub(super) const APPROACH: u8 = 0;
    const BREAK: u8 = 1;
    pub(super) const EXTEND: u8 = 2;
    pub(super) const STATE_NAMES: [&'static str; 3] = ["approach", "break", "extend"];

    pub(super) fn new(tactics: Tactics, seed: i64) -> Self {
        let mut s = AttackBrainState {
            tactics,
            state: Self::APPROACH,
            state_time_s: 0.0,
            on_target_s: 0.0,
            firing: false,
            lead_error_deg: 0.0,
            aim_offset_rad: (0.0, 0.0),
            seed,
            side: 1.0,
            rng: Pcg::seeded(seed),
            last_range_m: f64::INFINITY,
            hull_row: None,
        };
        s.reset();
        s
    }

    pub(super) fn reset(&mut self) {
        self.state = Self::APPROACH;
        self.state_time_s = 0.0;
        self.on_target_s = 0.0;
        self.firing = false;
        self.rng = Pcg::seeded(self.seed);
        self.side = if f64::from(self.rng.randf()) < 0.5 {
            1.0
        } else {
            -1.0
        };
        self.last_range_m = f64::INFINITY;
    }

    pub(super) fn restart(&mut self) {
        self.enter(Self::APPROACH);
        self.firing = false;
        self.last_range_m = f64::INFINITY;
    }

    fn enter(&mut self, next: u8) {
        self.state = next;
        self.state_time_s = 0.0;
        if next == Self::APPROACH {
            self.on_target_s = 0.0;
        }
        if next == Self::BREAK {
            self.side = if f64::from(self.rng.randf()) < 0.5 {
                1.0
            } else {
                -1.0
            };
        }
    }

    // Perpendicular to the line of sight, on the seeded side.
    fn across(&self, los_dir: Vector3) -> Vector3 {
        let up = if f64::from(dot(los_dir, UP)).abs() < 0.95 {
            UP
        } else {
            RIGHT
        };
        scale(normalized(cross(los_dir, up)), self.side as f32)
    }

    // `AttackBrain.engage`: one tick of the gun run. Returns whether the trigger is held.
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
        let los = sub(target_position, p.position);
        let range_m = f64::from(length(los));
        if range_m < 1e-3 {
            return false;
        }
        // The run's ranges and miss gate to a big hull's skin; centre to centre for every other target.
        let (gap_m, miss_m) = if surface_m > 0.0 {
            (maxf(range_m - surface_m, 1.0), self.tactics.fire_miss_m + 0.5 * surface_m)
        } else {
            (range_m, self.tactics.fire_miss_m)
        };
        self.last_range_m = range_m;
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
        let mut v_des = Vector3::ZERO;
        let mut face_dir = lead_dir;
        let t = self.tactics;
        let mut cap = t.max_speed_mps;
        match self.state {
            Self::APPROACH => {
                if gap_m < t.fire_range_m {
                    self.on_target_s += dt;
                }
                if gap_m < t.break_range_m || self.on_target_s >= t.max_time_on_target_s {
                    self.enter(Self::BREAK);
                } else {
                    let closing = if gap_m > t.near_range_m {
                        t.closing_far_mps
                    } else {
                        t.closing_near_mps
                    };
                    v_des = add(target_velocity, scale(los_dir, closing as f32));
                    cap = maxf(cap, f64::from(length(target_velocity))) + closing;
                    let dv = sub(v_des, p.velocity);
                    face_dir = if f64::from(length(dv)) < t.face_lead_delta_v_mps {
                        lead_dir
                    } else {
                        normalized(dv)
                    };
                    self.lead_error_deg = rad_to_deg(brain_maths::angle_to(&p.basis, lead_dir));
                    let cone_deg = minf(
                        t.fire_cone_deg,
                        rad_to_deg(libm::atan(miss_m / gap_m)),
                    );
                    self.firing = gap_m < t.fire_range_m
                        && (self.lead_error_deg < cone_deg
                            || self.lead_error_deg < t.fire_cone_deg
                                && self.hull_row.is_some_and(|row| strikes(tick, ship, row)))
                        && lane_clear(tick, range_m, target_id);
                }
            }
            Self::BREAK => {
                if self.state_time_s >= t.break_duration_s {
                    self.enter(Self::EXTEND);
                } else {
                    v_des = add(
                        target_velocity,
                        scale(self.across(los_dir), t.break_speed_mps as f32),
                    );
                    let dv = sub(v_des, p.velocity);
                    face_dir = if f64::from(length(dv)) > 1.0 {
                        normalized(dv)
                    } else {
                        p.forward
                    };
                }
            }
            _ => {
                if self.state_time_s >= t.extend_min_s && gap_m > t.extend_range_m {
                    self.enter(Self::APPROACH);
                } else {
                    v_des = sub(target_velocity, scale(los_dir, t.closing_far_mps as f32));
                    let dv = sub(v_des, p.velocity);
                    face_dir = if f64::from(length(dv)) > 1.0 {
                        normalized(dv)
                    } else {
                        p.forward
                    };
                }
            }
        }
        if t.max_speed_mps > 0.0 && f64::from(length(v_des)) > cap {
            v_des = scale(normalized(v_des), cap as f32);
        }
        cmd.rot = brain_maths::face(
            &p.basis,
            face_dir,
            ship.capability.rate_max,
            brain_maths::K_FACE,
        );
        seek_velocity(cmd, p, &ship.capability, v_des, false, wish);
        self.firing
    }
}

// Whether a bolt fired now, straight ahead, strikes the hull on row `row` before it burns out.
fn strikes(tick: &Tick, ship: &Ship, row: usize) -> bool {
    let (p, rows) = (&tick.p, tick.rows);
    let Some(hull) = rows.surface(row) else {
        return false;
    };
    let from = add(p.position, p.muzzle_offset);
    let flight = add(scale(p.forward, ship.muzzle_speed_mps as f32), sub(p.velocity, rows.velocities[row]));
    let to = add(from, scale(flight, ship.weapon_lifetime_s as f32));
    let (basis, origin) = (&rows.bases[row], rows.positions[row]);
    surface::sweep(hull, surface::into_body(basis, origin, from), surface::into_body(basis, origin, to), 0.0).is_some()
}
