//! The run down a lane into a jump gate's mouth (docs/research/traffic-control-design.md): the line-up onto a
//! departing ship's lane, the run-in along the gate's axis with its jump axis held on the gate's (Q14), and the hold at a
//! waiting point. One copy of the maths for every pilot: an AI ship the traffic control has told to line up flies it in
//! the brains' job, and the player's gate autopilot calls the same functions through `ScsLaneRun`.
//!
//! Ported from `GateLineUp`, `GateFacing` and `GateAutopilot` (M9.6-T14): vectors in 32 bits, scalars in 64, as the
//! GDScript did. Gate-local positions put the plane at z = 0 with departures flying +Z. Pure: plain data in and out.
use godot::builtin::{Basis, Vector3};

use crate::brain_maths::{self, Capability, FlightCmd};
use crate::kernels::{bars, pilot};
use crate::rows::Rows;
use crate::stopping;
use crate::v3::{
    add, col_c, cross, deg_to_rad, div_s, dot, length, length_squared, limit_length, neg, normalized, scale, sub, xform,
    xform_inv, BACK,
};

// `GateLineUp`.
pub const JOIN_AHEAD_M: f64 = 1200.0;
pub const JOIN_LAST_M: f64 = 300.0;
pub const BRAKE_REACTION_MIN_S: f64 = 1.0;
pub const DETOUR_OUT: f64 = 0.9;
// `GateAutopilot`.
pub const APPROACH_MPS: f64 = 1500.0;
pub const RUN_IN_MPS: f64 = 250.0;
pub const K_LATERAL: f64 = 0.4;
pub const MAX_LATERAL_MPS: f64 = 60.0;
pub const WAIT_SHORT_M: f64 = 600.0;
pub const DETOUR_RADIUS_M: f64 = 1600.0;
pub const FACE_DV_MPS: f64 = 30.0;
pub const LINED_UP_RADIUS_M: f64 = 150.0;
pub const LINED_UP_DEG: f64 = 15.0;
// `GateFacing`.
pub const ALIGNED_DEG: f64 = 3.0;
pub const TURN_MARGIN: f64 = 1.5;
pub const TURN_SETTLE_S: f64 = 1.0;
pub const HOLD_SHORT_M: f64 = 150.0;
pub const ON_LANE_M: f64 = 50.0;
// `StoppingDistance`.
pub const PLAN_MARGIN: f64 = 0.7;
pub const MIN_DECEL: f64 = 0.01;
/// A held ship turns to its facing once it is this near its waiting point, m.
pub const HOLD_FACE_M: f64 = 200.0;
/// A ship on an order keeps clear of the ships within this, m.
pub const SIGHT_M: f64 = 4000.0;

/// A 2D point or offset in the gate's plane, as GDScript's `Vector2`.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct V2 {
    pub x: f32,
    pub y: f32,
}

impl V2 {
    pub const fn new(x: f32, y: f32) -> Self {
        Self { x, y }
    }

    pub fn length(self) -> f64 {
        f64::from((self.x * self.x + self.y * self.y).sqrt())
    }

    pub fn distance_to(self, o: V2) -> f64 {
        V2::new(self.x - o.x, self.y - o.y).length()
    }

    fn angle(self) -> f64 {
        f64::from(libm::atan2f(self.y, self.x))
    }

    fn from_angle(a: f64) -> V2 {
        V2::new(libm::cos(a) as f32, libm::sin(a) as f32)
    }
}

/// The mouth's ellipse (`VortexFit.semi_axes`): half its width, half its height, m.
#[derive(Clone, Copy, Debug)]
pub struct Mouth {
    pub semi: V2,
}

impl Mouth {
    fn rim(&self) -> f64 {
        f64::from(self.semi.x.min(self.semi.y))
    }
}

fn v2(v: Vector3) -> V2 {
    V2::new(v.x, v.y)
}

fn angle_between(a: Vector3, b: Vector3) -> f64 {
    libm::atan2(f64::from(length(cross(a, b))), f64::from(dot(a, b)))
}

fn rate_min(cap: &Capability) -> f64 {
    f64::from(cap.rate_max.x.min(cap.rate_max.y))
}

/// `GateLineUp.reaction_s`: a quarter turn at the slower of pitch and yaw, never under `BRAKE_REACTION_MIN_S`.
pub fn reaction_s(cap: &Capability) -> f64 {
    BRAKE_REACTION_MIN_S.max((std::f64::consts::PI / 2.0) / rate_min(cap).max(0.01))
}

fn a_turning(cap: &Capability) -> f64 {
    cap.a_rcs_x.min(cap.a_rcs_y).min(cap.a_retro).max(0.01)
}

fn a_side(cap: &Capability) -> f64 {
    cap.a_rcs_x.min(cap.a_rcs_y).max(0.01)
}

/// `GateLineUp.stop_speed_mps`: the fastest drift a ship stops from within `distance_m`, its turn counted.
pub fn stop_speed_mps(distance_m: f64, cap: &Capability) -> f64 {
    let d = distance_m.max(0.0);
    let a_t = a_turning(cap);
    let a_after = cap.a_main.max(a_t);
    let r = reaction_s(cap);
    let while_turning_m = 0.5 * a_t * r * r;
    if d <= while_turning_m {
        return (2.0 * a_t * d).sqrt();
    }
    a_t * r + a_after * ((r * r + 2.0 * (d - while_turning_m) / a_after).sqrt() - r)
}

/// `GateLineUp.mouth_brake_mps`: the fastest drift across `lane` at the join point that still brakes inside the mouth.
pub fn mouth_brake_mps(mouth: &Mouth, lane: V2, cap: &Capability) -> f64 {
    let room = mouth.rim() - lane.length() - LINED_UP_RADIUS_M;
    if room <= 0.0 {
        return 0.0;
    }
    (2.0 * a_side(cap) * room).sqrt()
}

/// `GateLineUp.arrival_mps`: the run-in's speed, no faster across the lane than `across_cap_mps`.
pub fn arrival_mps(local: Vector3, target: Vector3, run_in_mps: f64, across_cap_mps: f64) -> f64 {
    let course = normalized(sub(target, local));
    let across = v2(course).length();
    if across * run_in_mps <= across_cap_mps {
        return run_in_mps;
    }
    across_cap_mps.max(0.0) / across
}

/// `GateLineUp.flows_in`: heading in along its lane, it passes the last join point near enough to latch there.
pub fn flows_in(local: Vector3, lv: Vector3, lane: V2, mouth: &Mouth) -> bool {
    let speed = f64::from(length(lv));
    if local.z >= 0.0 || speed <= 1.0 || f64::from(lv.z) < speed * libm::cos(deg_to_rad(LINED_UP_DEG)) {
        return false;
    }
    let to_join_s = (-JOIN_LAST_M - f64::from(local.z)).max(0.0) / f64::from(lv.z);
    let t = to_join_s as f32;
    let at_join = V2::new(local.x + lv.x * t, local.y + lv.y * t);
    let rim_m = mouth.rim() - lane.length();
    at_join.distance_to(lane) <= rim_m.clamp(0.0, LINED_UP_RADIUS_M)
}

/// `GateLineUp.line_up_target_of`: the join point ahead on the lane; behind the plane, out past the arms first.
pub fn line_up_target_of(local: Vector3, lane: V2) -> Vector3 {
    if local.z < 0.0 {
        let z = (f64::from(local.z) + JOIN_AHEAD_M).min(-JOIN_LAST_M);
        return Vector3::new(lane.x, lane.y, z as f32);
    }
    let radial = v2(local);
    let quarter = std::f64::consts::PI / 2.0;
    let eighth = std::f64::consts::PI / 4.0;
    let angle = if radial.length() > 1.0 { radial.angle() } else { eighth };
    let diagonal = eighth + ((angle - eighth) / quarter).round() * quarter;
    let r = DETOUR_RADIUS_M.max(radial.length()) as f32;
    let dir = V2::from_angle(diagonal);
    let side = V2::new(dir.x * r, dir.y * r);
    if radial.length() < DETOUR_RADIUS_M * DETOUR_OUT {
        return Vector3::new(side.x, side.y, local.z);
    }
    Vector3::new(side.x, side.y, -JOIN_LAST_M as f32)
}

/// `GateLineUp.line_up_velocity`: the gate-local velocity toward the join point, braked to stop there unless it flows in.
pub fn line_up_velocity(local: Vector3, lv: Vector3, lane: V2, run_in_mps: f64, mouth: &Mouth, cap: &Capability) -> Vector3 {
    let target = line_up_target_of(local, lane);
    let to = sub(target, local);
    let dist = f64::from(length(to));
    if dist < 1e-3 {
        return Vector3::ZERO;
    }
    let arrive = arrival_mps(local, target, run_in_mps, mouth_brake_mps(mouth, lane, cap));
    let stop_at = if local.z < 0.0 {
        Vector3::new(lane.x, lane.y, -JOIN_LAST_M as f32)
    } else {
        target
    };
    let brake = stop_speed_mps(f64::from(length(sub(stop_at, local))), cap) * PLAN_MARGIN;
    let speed = if flows_in(local, lv, lane, mouth) {
        arrive
    } else {
        arrive.min(brake)
    };
    scale(div_s(to, dist as f32), APPROACH_MPS.min(speed) as f32)
}

/// `GateFacing.nose_for`: the nose that puts the jump axis on `axis` (tail first: the other way).
pub fn nose_for(axis: Vector3, reverse: bool) -> Vector3 {
    if reverse { neg(axis) } else { axis }
}

/// `GateFacing.jump_axis` of a ship with `basis`.
pub fn jump_axis(basis: &Basis, reverse: bool) -> Vector3 {
    let nose = neg(normalized(col_c(basis)));
    if reverse { neg(nose) } else { nose }
}

/// `GateFacing.turn_s`: how long a turn of `angle_rad` takes to settle within `ALIGNED_DEG`.
pub fn turn_s(angle_rad: f64, cap: &Capability) -> f64 {
    let rate = rate_min(cap).max(0.005);
    let settle_from = rate / brain_maths::K_FACE;
    let target = deg_to_rad(ALIGNED_DEG);
    if angle_rad <= target {
        return 0.0;
    }
    let mut t = (angle_rad - settle_from).max(0.0) / rate;
    t += libm::log(angle_rad.min(settle_from).max(target) / target) / brain_maths::K_FACE;
    t * TURN_MARGIN + TURN_SETTLE_S
}

/// `GateFacing.run_in_cap_mps`: no faster than lets the jump axis come round before the plane (INF once aligned).
pub fn run_in_cap_mps(to_plane_m: f64, angle_rad: f64, cap: &Capability) -> f64 {
    if angle_rad <= deg_to_rad(ALIGNED_DEG) {
        return f64::INFINITY;
    }
    let room = (to_plane_m - HOLD_SHORT_M).max(0.0);
    let stop = stop_speed_mps(room, cap) * PLAN_MARGIN;
    stop.min(room / turn_s(angle_rad, cap))
}

/// `GateFacing.onto_lane_cap_mps`: no faster than the RCS brings the ship onto its lane before the plane.
pub fn onto_lane_cap_mps(to_plane_m: f64, lateral_m: f64, cap: &Capability) -> f64 {
    let off = lateral_m - ON_LANE_M;
    if off <= 0.0 {
        return f64::INFINITY;
    }
    to_plane_m.max(0.0) * PLAN_MARGIN / (2.0 * off / a_side(cap)).sqrt()
}

/// `GateFacing.lateral_pull`: back onto the axis on the RCS, no faster than it can brake.
pub fn lateral_pull(lateral: Vector3, cap: Option<&Capability>) -> Vector3 {
    let mut limit = MAX_LATERAL_MPS;
    if let Some(c) = cap {
        limit = limit.min((2.0 * a_side(c) * f64::from(length(lateral))).sqrt() * PLAN_MARGIN);
    }
    limit_length(scale(neg(lateral), K_LATERAL as f32), limit as f32)
}

// `GateAutopilot._fly`: the nose on the velocity error while it is large, else on `course`; every thruster on `all_axes`.
fn fly(velocity: Vector3, v_des: Vector3, basis: &Basis, cap: &Capability, course: Vector3, all_axes: bool) -> FlightCmd {
    let mut cmd = FlightCmd::default();
    let dv = sub(v_des, velocity);
    let nose = if f64::from(length(dv)) > FACE_DV_MPS { dv } else { course };
    if f64::from(length(nose)) > 1e-6 {
        cmd.rot = brain_maths::face(basis, nose, cap.rate_max, brain_maths::K_FACE);
    }
    let seek = brain_maths::seek(velocity, v_des, basis, cap, brain_maths::HORIZON_S, all_axes);
    brain_maths::apply_seek(&mut cmd, &seek);
    cmd
}

/// `GateAutopilot.fly_at`.
pub fn fly_at(velocity: Vector3, v_des: Vector3, basis: &Basis, cap: &Capability, all_axes: bool, course: Vector3) -> FlightCmd {
    let course = if length_squared(course) < 1e-12 { v_des } else { course };
    fly(velocity, v_des, basis, cap, course, all_axes)
}

/// `GateAutopilot.line_up`: toward `target`, arriving at `arrive_mps` or the speed it can still brake from.
pub fn line_up(position: Vector3, velocity: Vector3, basis: &Basis, target: Vector3, cap: &Capability, arrive_mps: f64) -> FlightCmd {
    let to = sub(target, position);
    let dist = f64::from(length(to));
    let brake_mps = (2.0 * cap.a_main.max(MIN_DECEL) * dist.max(0.0)).sqrt() * PLAN_MARGIN;
    let speed = APPROACH_MPS.min(arrive_mps.max(brake_mps));
    let v_des = if dist > 1e-3 {
        scale(div_s(to, dist as f32), speed as f32)
    } else {
        Vector3::ZERO
    };
    fly(velocity, v_des, basis, cap, v_des, false)
}

/// `GateAutopilot.follow_axis`: along `axis` at `speed`, pulled onto it on the RCS, the jump axis held on the gate's.
#[allow(clippy::too_many_arguments)]
pub fn follow_axis(
    position: Vector3,
    velocity: Vector3,
    basis: &Basis,
    centre: Vector3,
    axis: Vector3,
    up: Vector3,
    speed: f64,
    cap: &Capability,
    reverse: bool,
) -> FlightCmd {
    follow_axis_clear(position, velocity, basis, centre, axis, up, speed, cap, reverse, |wish| wish)
}

// `follow_axis` with its wish passed through `clear`. While somebody is in the way it is not pulled back onto the axis: the pull would
// lead it across in front of them.
#[allow(clippy::too_many_arguments)]
fn follow_axis_clear(
    position: Vector3,
    velocity: Vector3,
    basis: &Basis,
    centre: Vector3,
    axis: Vector3,
    up: Vector3,
    speed: f64,
    cap: &Capability,
    reverse: bool,
    mut clear: impl FnMut(Vector3) -> Vector3,
) -> FlightCmd {
    let rel = sub(position, centre);
    let lateral = sub(rel, scale(axis, dot(rel, axis)));
    let onward = scale(axis, speed as f32);
    let wish = add(onward, lateral_pull(lateral, Some(cap)));
    let mut v_des = clear(wish);
    if v_des != wish {
        v_des = clear(onward);
    }
    let mut cmd = FlightCmd {
        rot: brain_maths::face(basis, nose_for(axis, reverse), cap.rate_max, brain_maths::K_FACE),
        ..FlightCmd::default()
    };
    let seek = brain_maths::seek(velocity, v_des, basis, cap, brain_maths::HORIZON_S, true);
    brain_maths::apply_seek(&mut cmd, &seek);
    if length_squared(up) > 1e-12 {
        cmd.rot.z = brain_maths::align_roll(basis, up, cap.rate_max, brain_maths::K_FACE) as f32;
    }
    cmd
}

/// `GateAutopilot.run_in`: the player's run-in, at the plane no sooner than the vortex opens (`open_in_s`, INF while shut).
#[allow(clippy::too_many_arguments)]
pub fn run_in(
    position: Vector3,
    velocity: Vector3,
    basis: &Basis,
    centre: Vector3,
    axis: Vector3,
    up: Vector3,
    open_in_s: f64,
    cap: &Capability,
    reverse: bool,
) -> FlightCmd {
    let to_plane = -f64::from(dot(sub(position, centre), axis));
    let mut speed = RUN_IN_MPS;
    if open_in_s == f64::INFINITY {
        speed = speed.min((to_plane - WAIT_SHORT_M).max(0.0) * 0.25);
    } else if open_in_s > 0.0 && to_plane > 0.0 {
        speed = speed.min(to_plane / open_in_s);
    }
    speed = speed.min(run_in_cap_mps(to_plane, angle_between(jump_axis(basis, reverse), axis), cap));
    follow_axis(position, velocity, basis, centre, axis, up, speed, cap, reverse)
}

/// What a departing AI ship's lane run needs beside its own pose: the gate's frame and mouth, its lane and speed, and the
/// vortex's state as the traffic control last saw it.
#[derive(Clone, Copy, Debug)]
pub struct Lane {
    /// The gate's basis, orthonormal; its +Z (`BACK`) is the departure axis.
    pub gate_basis: Basis,
    pub mouth: Mouth,
    pub lane: V2,
    pub speed_mps: f64,
    pub open_in_s: f64,
    pub hold_short: bool,
    pub paced: bool,
    pub reverse: bool,
    /// Latched onto the run-in (`GateLineUp.latched`, decided by the control).
    pub latched: bool,
}

/// The lane run's command for a ship at `local` (gate-local; `centre` its lane at the plane and `position` World, in the
/// same frame) with `velocity` against the gate's rest: the run-in once latched (`GateLineUp.run_in_command`), else the
/// line-up toward its join point (`GateLineUp.command`).
pub fn lane_command(l: &Lane, local: Vector3, position: Vector3, centre: Vector3, velocity: Vector3, basis: &Basis, cap: &Capability) -> FlightCmd {
    lane_command_clear(l, local, position, centre, velocity, basis, cap, |wish| wish)
}

// `lane_command` with its wish passed through `clear`.
#[allow(clippy::too_many_arguments)]
fn lane_command_clear(
    l: &Lane,
    local: Vector3,
    position: Vector3,
    centre: Vector3,
    velocity: Vector3,
    basis: &Basis,
    cap: &Capability,
    mut clear: impl FnMut(Vector3) -> Vector3,
) -> FlightCmd {
    let axis = normalized(xform(&l.gate_basis, BACK));
    if l.latched {
        return gate_run_in_clear(l, centre, axis, local, position, basis, velocity, cap, clear);
    }
    let facing = if local.z < 0.0 { nose_for(axis, l.reverse) } else { Vector3::ZERO };
    let v_des = xform(
        &l.gate_basis,
        line_up_velocity(local, xform_inv(&l.gate_basis, velocity), l.lane, l.speed_mps, &l.mouth, cap),
    );
    fly_at(velocity, clear(v_des), basis, cap, true, facing)
}

/// `GateLineUp.run_in_command`.
#[allow(clippy::too_many_arguments)]
pub fn gate_run_in(
    l: &Lane,
    centre: Vector3,
    axis: Vector3,
    local: Vector3,
    position: Vector3,
    basis: &Basis,
    velocity: Vector3,
    cap: &Capability,
) -> FlightCmd {
    gate_run_in_clear(l, centre, axis, local, position, basis, velocity, cap, |wish| wish)
}

// `gate_run_in` with its wish passed through `clear`.
#[allow(clippy::too_many_arguments)]
fn gate_run_in_clear(
    l: &Lane,
    centre: Vector3,
    axis: Vector3,
    local: Vector3,
    position: Vector3,
    basis: &Basis,
    velocity: Vector3,
    cap: &Capability,
    clear: impl FnMut(Vector3) -> Vector3,
) -> FlightCmd {
    let unit = normalized(axis);
    let to_plane = -f64::from(local.z);
    let mut speed = l.speed_mps;
    if l.open_in_s == f64::INFINITY && l.hold_short {
        speed = speed.min((to_plane - WAIT_SHORT_M).max(0.0) * 0.25);
    } else if l.open_in_s > 0.0 && l.open_in_s < f64::INFINITY {
        speed = speed.min(to_plane.max(0.0) / l.open_in_s);
    }
    speed = speed.min(run_in_cap_mps(to_plane, angle_between(jump_axis(basis, l.reverse), unit), cap));
    if !l.paced {
        let rel = sub(position, centre);
        let lateral = f64::from(length(sub(rel, scale(unit, dot(rel, unit)))));
        speed = speed.min(onto_lane_cap_mps(to_plane, lateral, cap));
    }
    follow_axis_clear(position, velocity, basis, centre, unit, Vector3::ZERO, speed, cap, l.reverse, clear)
}

/// A held ship: to its waiting point `at`, no faster than it can stop there, its turn counted (others wait beside it), then turned
/// to `facing` (zero: whatever way it lies).
pub fn hold(position: Vector3, velocity: Vector3, basis: &Basis, at: Vector3, facing: Vector3, cap: &Capability) -> FlightCmd {
    hold_clear(position, velocity, basis, at, facing, cap, |wish| wish)
}

// `hold` with its wish passed through `clear`.
fn hold_clear(
    position: Vector3,
    velocity: Vector3,
    basis: &Basis,
    at: Vector3,
    facing: Vector3,
    cap: &Capability,
    mut clear: impl FnMut(Vector3) -> Vector3,
) -> FlightCmd {
    let to = sub(at, position);
    let dist = f64::from(length(to));
    let mut speed = APPROACH_MPS.min(stop_speed_mps(dist, cap) * PLAN_MARGIN);
    let braking = braking_nose(velocity, basis, to, cap);
    if let Braking::About(mps) = braking {
        speed = speed.min(mps);
    }
    let v_des = if dist > 1e-3 { scale(div_s(to, dist as f32), speed as f32) } else { Vector3::ZERO };
    let v_des = clear(v_des);
    let mut cmd = fly(velocity, v_des, basis, cap, v_des, true);
    match braking {
        Braking::About(_) => cmd.rot = brain_maths::face(basis, neg(velocity), cap.rate_max, brain_maths::K_FACE),
        Braking::NoseFirst => cmd.rot = brain_maths::face(basis, to, cap.rate_max, brain_maths::K_FACE),
        Braking::Free => {}
    }
    let near = dist <= HOLD_FACE_M && !matches!(braking, Braking::About(_));
    if near && length_squared(facing) > 1e-12 && f64::from(length(sub(Vector3::ZERO, velocity))) <= FACE_DV_MPS {
        cmd.rot = brain_maths::face(basis, facing, cap.rate_max, brain_maths::K_FACE);
    }
    cmd
}

// How a ship on its way to a point it is to stop at holds its nose (`stopping`).
enum Braking {
    // Its tail on the way, no faster than this, m/s.
    About(f64),
    // On the way: turning about would only take it farther.
    NoseFirst,
    // Wherever the change of velocity it wants asks for.
    Free,
}

// `to`: from the ship to its point. One that does not fly toward it yet is free.
fn braking_nose(velocity: Vector3, basis: &Basis, to: Vector3, cap: &Capability) -> Braking {
    let (mps, room) = (f64::from(length(velocity)), f64::from(length(to)));
    if mps < 1.0 || f64::from(dot(velocity, to)) < std::f64::consts::FRAC_1_SQRT_2 * mps * room {
        return Braking::Free;
    }
    let off_course = angle_between(neg(col_c(basis)), velocity);
    let (nose_first, about) = stopping::ways_to_stop_m(cap, mps, off_course);
    if stopping::brakes_about(cap, room, mps, off_course) {
        Braking::About(stopping::about_mps(cap, room, off_course))
    } else if nose_first <= about {
        Braking::NoseFirst
    } else {
        Braking::Free
    }
}

/// What the traffic control told one AI ship (`TrafficControl`, packed by `LaneOrders`): hold at a waiting point, or run
/// its lane into a gate's mouth.
#[derive(Clone, Copy, Debug)]
pub struct Order {
    pub body_id: i64,
    pub run: bool,
    /// The gate's origin, universe.
    pub gate_origin: [f64; 3],
    /// The frame's rest velocity the gate moves with.
    pub rest: Vector3,
    pub lane: Lane,
    /// A held ship's waiting point, universe, and the way it turns there.
    pub hold_at: [f64; 3],
    pub facing: Vector3,
}

/// Numbers per packed order (`LaneOrders.FLOATS`).
pub const ORDER_FLOATS: usize = 29;
const FLAG_HOLD_SHORT: u32 = 1;
const FLAG_PACED: u32 = 2;
const FLAG_REVERSE: u32 = 4;
const FLAG_LATCHED: u32 = 8;

/// The orders from their packed numbers and body ids: mode, gate origin (3), gate basis columns (9), rest velocity (3),
/// mouth semi-axes (2), lane (2), speed, open-in seconds (negative: shut), flags, waiting point (3), facing (3).
pub fn unpack(floats: &[f64], ids: &[i64]) -> Vec<Order> {
    let mut out = Vec::with_capacity(ids.len());
    for (k, &body_id) in ids.iter().enumerate() {
        let Some(f) = floats.get(k * ORDER_FLOATS..(k + 1) * ORDER_FLOATS) else {
            break;
        };
        let v = |i: usize| Vector3::new(f[i] as f32, f[i + 1] as f32, f[i + 2] as f32);
        let flags = f[22] as u32;
        out.push(Order {
            body_id,
            run: f[0] != 0.0,
            gate_origin: [f[1], f[2], f[3]],
            rest: v(13),
            lane: Lane {
                gate_basis: Basis::from_cols(v(4), v(7), v(10)),
                mouth: Mouth { semi: V2::new(f[16] as f32, f[17] as f32) },
                lane: V2::new(f[18] as f32, f[19] as f32),
                speed_mps: f[20],
                open_in_s: if f[21] < 0.0 { f64::INFINITY } else { f[21] },
                hold_short: flags & FLAG_HOLD_SHORT != 0,
                paced: flags & FLAG_PACED != 0,
                reverse: flags & FLAG_REVERSE != 0,
                latched: flags & FLAG_LATCHED != 0,
            },
            hold_at: [f[23], f[24], f[25]],
            facing: v(26),
        });
    }
    out
}

fn world_of(universe: [f64; 3], origin: [f64; 3]) -> Vector3 {
    Vector3::new(
        (universe[0] - origin[0]) as f32,
        (universe[1] - origin[1]) as f32,
        (universe[2] - origin[2]) as f32,
    )
}

/// The command `order` gives a ship at `position` (World, the frame whose universe origin is `origin`) moving at
/// `velocity` (World) with `basis`. `clear` keeps the velocity it wants (World) off the other ships (`keep_clear`); one paced to
/// its leader keeps its line. `off_arms` keeps it off the gates' arms (`keep_off_arms`), but on its run-in: the lane leads between them,
/// and only one that dodges somebody there may come at one.
#[allow(clippy::too_many_arguments)]
pub fn order_command(
    order: &Order,
    origin: [f64; 3],
    position: Vector3,
    velocity: Vector3,
    basis: &Basis,
    cap: &Capability,
    mut clear: impl FnMut(Vector3) -> Vector3,
    off_arms: impl Fn(Vector3) -> Vector3,
) -> FlightCmd {
    let rel_velocity = sub(velocity, order.rest);
    let runs_in = order.run && order.lane.latched;
    let alone = order.run && order.lane.paced;
    let round = |wish: Vector3| {
        let wished = add(wish, order.rest);
        let mut kept = if alone { wished } else { clear(wished) };
        if !runs_in || kept != wished {
            kept = off_arms(kept);
        }
        if kept == wished { wish } else { sub(kept, order.rest) }
    };
    if !order.run {
        return hold_clear(position, rel_velocity, basis, world_of(order.hold_at, origin), order.facing, cap, round);
    }
    let gate = world_of(order.gate_origin, origin);
    let l = &order.lane;
    let local = xform_inv(&l.gate_basis, sub(position, gate));
    let centre = add(gate, xform(&l.gate_basis, Vector3::new(l.lane.x, l.lane.y, 0.0)));
    lane_command_clear(l, local, position, centre, rel_velocity, basis, cap, round)
}

/// `wish` (World) of the ship at row `own` turned aside for any of the `ships` in its way, as its pilot would by itself. The big
/// hulls are left to the control, whose lanes and places keep clear of them.
pub fn keep_clear(rows: &Rows, ships: &[u32], own: usize, ship: &pilot::Ship, near: &mut Vec<i32>, wish: Vector3) -> Vector3 {
    near.clear();
    near.extend(ships.iter().filter(|&&r| {
        let j = r as usize;
        j != own && rows.surface(j).is_none() && f64::from(length(sub(rows.positions[j], ship.position))) <= SIGHT_M
    }).map(|&r| r as i32));
    pilot::avoid(rows, ship, near, &[], 0, wish).v_des
}

/// `wish` (World) of a ship on an order turned aside for the arms of the `gates` near it.
pub fn keep_off_arms(gates: &Rows, ship: &pilot::Ship, wish: Vector3) -> Vector3 {
    (0..gates.ids.len()).fold(wish, |wish, j| {
        let far = f64::from(length(sub(gates.positions[j], ship.position))) - gates.radii[j] > SIGHT_M;
        if far { wish } else { bars::avoid_bars(gates, ship, &[j as i32], wish).v_des }
    })
}

#[cfg(test)]
mod tests;
