//! The flight force step's maths (`ScsFlightStep`, N4): `FlightModel.compute`, the `SpeedGovernor` and the forces
//! `Ship._physics_process` applies, as values the step then applies through the physics server.
use godot::builtin::{Basis, Vector3};

use crate::v3::{
    AXIS_SIGN, add, clamp_cw, clampf, div_s, dot, is_zero_approx, length, maxf, minf, mul_cw,
    neg, normalized, scale, signf, sub, xform, xform_inv,
};

pub const GROUPS: usize = 4;
// `FlightAssist.FACE_DECEL_FRACTION`.
pub const FACE_DECEL_FRACTION: f64 = 0.5;
// `FlightAssist.TRIM_LEAST_SHARE`: a side is trimmed for a turn only when its engines at full turn the ship at least this much of what
// its thrusters do.
pub const TRIM_LEAST_SHARE: f64 = 0.15;

/// A ship's type and nozzles, as `register` snapshots them: what the maths reads.
pub struct Body {
    pub spec: Spec,
    pub nozzle_groups: Vec<usize>,
    pub nozzle_positions: Vec<Vector3>,
    pub nozzle_exhausts: Vec<Vector3>,
    pub torque_axes: [Vector3; GROUPS],
    pub main_total: f64,
    pub retro_total: f64,
    pub trims: bool,
}

/// What a ship's speed is read against (D67): its reference's velocity in the local frame and that reference's own
/// acceleration. The brake, the thrust fade, the assist's safe speed and the hard ceiling read `v - velocity`, and the
/// brake holds station on the reference with `accel` as feed-forward. Zero while the frame rides its anchor and the
/// anchor is the reference, where every result keeps its old bits.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Rest {
    pub velocity: Vector3,
    pub accel: Vector3,
}

impl Rest {
    pub const ZERO: Rest = Rest { velocity: Vector3::ZERO, accel: Vector3::ZERO };

    pub fn is_zero(&self) -> bool {
        self.velocity == Vector3::ZERO && self.accel == Vector3::ZERO
    }
}

/// What one tick gives the step to apply and to hand back: the RCS force, the torque, the assist's cap, the environment
/// force, the velocity after the hard ceiling (when it clamps), and the output rows. The nozzle forces at their world
/// positions go into the buffer the caller passes `tick` (its own scratch, so a thread owns one).
pub struct Applied {
    pub rcs_w: Vector3,
    pub torque_w: Vector3,
    pub cap: Option<Vector3>,
    pub env_force: Vector3,
    pub clamped: Option<Vector3>,
    pub out_vectors: [Vector3; 10],
    pub out_scalars: [f64; 12],
}

/// What of a ship's drive can fire, as `FlightModel.Drive` counts it: only its turning without reaction mass, and nothing at
/// all once it is dead (its engines shot out, or nobody at its helm).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Drive {
    Dry,
    #[default]
    Full,
    Dead,
}

impl Drive {
    pub fn of(code: u8) -> Self {
        match code {
            0 => Drive::Dry,
            2 => Drive::Dead,
            _ => Drive::Full,
        }
    }
}

/// One tick for one ship: the model in the body frame, then the ship's force application in the world frame
/// (`Ship._physics_process`), with the pod-yaw assist state carried in `pod_yaw` and the nozzle forces (force, world
/// position) written into `nozzle_forces`, the caller's buffer. `env_w` is the pull the ship feels; `rest` is what its
/// speed is read against.
#[allow(clippy::too_many_arguments)]
pub fn tick(
    body: &Body,
    pod_yaw: &mut f64,
    cmd: &Cmd,
    basis: &Basis,
    v_w: Vector3,
    w_w: Vector3,
    env_w: Vector3,
    rest: Rest,
    assist_on: bool,
    dt: f64,
    drive: Drive,
    nozzle_forces: &mut Vec<(Vector3, Vector3)>,
) -> Applied {
    // Speed against the reference; the brake's feed-forward is the pull less what the reference itself falls with.
    let at_rest = rest.is_zero();
    let v_rel = if at_rest { v_w } else { sub(v_w, rest.velocity) };
    let env_ff = if at_rest { env_w } else { sub(env_w, rest.accel) };
    let v_b = xform_inv(basis, v_rel);
    let w_b = xform_inv(basis, w_w);
    let env_b = xform_inv(basis, env_ff);
    let out = compute(
        body,
        pod_yaw,
        cmd,
        v_b,
        w_b,
        env_b,
        assist_on,
        dt,
        drive,
    );
    let spec = &body.spec;
    // The ship's part: the governor's gain on every thrust, the forces at the nozzles, the assist's speed cap and the
    // environment, then the hard ceiling.
    let mass_f = spec.mass as f32;
    let env_force = scale(env_w, mass_f);
    let mut applied = env_force;
    let gain = thrust_gain(f64::from(length(v_rel)), spec.speed_limit_mps) as f32;
    nozzle_forces.clear();
    for k in 0..body.nozzle_groups.len() {
        let level = out.levels[body.nozzle_groups[k]];
        let magnitude = level * group_thrust(spec, body.nozzle_groups[k]);
        let force_b = scale(neg(body.nozzle_exhausts[k]), magnitude as f32);
        let force_w = scale(xform(basis, force_b), gain);
        let at_w = xform(basis, body.nozzle_positions[k]);
        nozzle_forces.push((force_w, at_w));
        applied = add(applied, force_w);
    }
    let rcs_w = scale(xform(basis, out.rcs_force), gain);
    applied = add(applied, rcs_w);
    let torque_w = xform(basis, out.tau_rcs);
    let cap = if assist_on {
        let net = scale(xform(basis, add(out.pod_force, out.rcs_force)), gain);
        let cap = assist_cap_correction(net, v_rel, spec.assist_speed_max_mps);
        applied = add(applied, cap);
        Some(cap)
    } else {
        None
    };
    let mut v_after = v_w;
    let mut clamped = None;
    if spec.speed_limit_mps > 0.0 && f64::from(length(v_rel)) > spec.speed_limit_mps {
        let capped = scale(normalized(v_rel), spec.speed_limit_mps as f32);
        v_after = if at_rest { capped } else { add(rest.velocity, capped) };
        clamped = Some(v_after);
    }
    Applied {
        rcs_w,
        torque_w,
        cap,
        env_force,
        clamped,
        out_vectors: [
            applied,
            torque_w,
            out.pod_force,
            out.tau_pods,
            out.rcs_force,
            out.tau_rcs,
            level_of(out.rcs_force, spec.rcs_force_max),
            level_of(out.tau_rcs, spec.rcs_torque_max),
            out.rate_target,
            v_after,
        ],
        out_scalars: [
            out.levels[0],
            out.levels[1],
            out.levels[2],
            out.levels[3],
            out.trim,
            out.pod_yaw_cmd,
            out.mass_flow,
            out.face_error,
            f64::from(u8::from(out.braking)),
            f64::from(u8::from(out.facing)),
            f64::from(u8::from(out.tracking)),
            f64::from(u8::from(drive == Drive::Dry)),
        ],
    }
}

// A ship type as `ShipSpec` holds it, in the units the flight model reads.
pub struct Spec {
    pub mass: f64,
    pub pod_main_thrust: f64,
    pub pod_retro_thrust: f64,
    pub assist_gain_k: f64,
    pub pod_yaw_gain: f64,
    pub pod_yaw_deadzone: f64,
    pub pod_yaw_smoothing_s: f64,
    pub brake_gain_k: f64,
    pub exhaust_velocity: f64,
    pub speed_limit_mps: f64,
    pub assist_speed_max_mps: f64,
    pub inertia: Vector3,
    pub rcs_force_max: Vector3,
    pub rcs_torque_max: Vector3,
    pub rate_max_rad: Vector3,
}

// One tick's command for one ship, in pilot terms as `FlightCommand` carries them.
pub struct Cmd {
    pub levels: [f64; GROUPS],
    pub strafe: Vector3,
    pub rot: Vector3,
    pub track_dir_b: Vector3,
    pub track_rate_b: Vector3,
    pub face_dir_b: Vector3,
    pub brake: bool,
    pub autotrack: bool,
}

// What `FlightModel.compute` reports, the parts the batch hands back.
pub struct ModelOut {
    pub levels: [f64; GROUPS],
    pub pod_force: Vector3,
    pub tau_pods: Vector3,
    pub rcs_force: Vector3,
    pub tau_rcs: Vector3,
    pub rate_target: Vector3,
    pub trim: f64,
    pub pod_yaw_cmd: f64,
    pub mass_flow: f64,
    pub face_error: f64,
    pub braking: bool,
    pub facing: bool,
    pub tracking: bool,
}

// `FlightModel.compute`: one tick of architecture 5.2, body frame. The maths repeats GDScript's: 32-bit vectors,
// 64-bit scalars, a scalar rounded to 32 bits before it scales a vector, the engine's order of operations and no fused
// multiply-add, so both paths give the same forces bit for bit.
#[allow(clippy::too_many_arguments)]
pub fn compute(
    body: &Body,
    pod_yaw: &mut f64,
    cmd: &Cmd,
    v_b: Vector3,
    w_b: Vector3,
    env_b: Vector3,
    assist_on: bool,
    dt: f64,
    drive: Drive,
) -> ModelOut {
    let spec = &body.spec;
    // 1. Pilot demand per nozzle group and RCS translation.
    let mut levels = cmd.levels;
    let mut rcs_force = Vector3::new(
        (f64::from(cmd.strafe.x) * f64::from(spec.rcs_force_max.x)) as f32,
        (f64::from(cmd.strafe.y) * f64::from(spec.rcs_force_max.y)) as f32,
        0.0,
    );
    // 2. Brake overrides all translational demand: symmetric sides, so zero pod torque.
    if cmd.brake {
        let a_des = sub(scale(v_b, (-spec.brake_gain_k) as f32), env_b);
        let f_z = clampf(
            spec.mass * f64::from(a_des.z),
            -body.main_total,
            body.retro_total,
        );
        let main_level = if f_z < 0.0 && body.main_total > 0.0 {
            -f_z / body.main_total
        } else {
            0.0
        };
        let retro_level = if f_z > 0.0 && body.retro_total > 0.0 {
            f_z / body.retro_total
        } else {
            0.0
        };
        levels = [main_level, main_level, retro_level, retro_level];
        rcs_force = clamp_cw(
            scale(Vector3::new(a_des.x, a_des.y, 0.0), spec.mass as f32),
            neg(spec.rcs_force_max),
            spec.rcs_force_max,
        );
    }
    // 2b. No reaction mass, or a dead drive: nothing that burns it can fire.
    match drive {
        Drive::Full => {}
        Drive::Dry | Drive::Dead => {
            levels = [0.0; GROUPS];
            rcs_force = Vector3::ZERO;
        }
    }
    // 3. Pod torque about the centre of mass at the demanded levels.
    let mut group_torque_y = [0.0f64; GROUPS];
    let mut tau_pods = pod_torque(body, &levels, &mut group_torque_y);
    // 4. Rotation.
    let tracking = drive != Drive::Dead && cmd.autotrack && !cmd.brake && !is_zero_approx(cmd.track_dir_b);
    let mut lam = 1.0;
    let mut rate_target = Vector3::ZERO;
    let mut facing = false;
    let mut face_error = 0.0;
    let mut pod_yaw_cmd = 0.0;
    if assist_on {
        update_pod_yaw(spec, pod_yaw, cmd, dt);
    }
    let tau_rcs;
    if drive == Drive::Dead {
        tau_rcs = Vector3::ZERO; // it goes on turning as it did
    } else if cmd.brake {
        // 4c. All stop, or the nose onto `face_dir_b`; RCS supplies the whole rate-controller torque.
        let w_face = face_rate_target(spec, cmd.face_dir_b);
        tau_rcs = clamp_cw(
            sub(rate_torque(spec, w_face, w_b), tau_pods),
            neg(spec.rcs_torque_max),
            spec.rcs_torque_max,
        );
        rate_target = w_face;
        facing = !is_zero_approx(cmd.face_dir_b);
        face_error = f64::from(length(face_error_vector(cmd.face_dir_b)));
    } else if assist_on || tracking {
        let mut w_target;
        if tracking {
            w_target = track_rate_target(spec, cmd.track_dir_b, cmd.track_rate_b);
            w_target.z = (f64::from(cmd.rot.z)
                * f64::from(AXIS_SIGN.z)
                * f64::from(spec.rate_max_rad.z)) as f32;
            facing = true;
            face_error = f64::from(length(face_error_vector(cmd.track_dir_b)));
        } else {
            let rot = Vector3::new(
                cmd.rot.x,
                clampf(
                    f64::from(cmd.rot.y) + pod_yaw_command(spec, *pod_yaw),
                    -1.0,
                    1.0,
                ) as f32,
                cmd.rot.z,
            );
            w_target = mul_cw(mul_cw(rot, AXIS_SIGN), spec.rate_max_rad);
        }
        // 4b. Rate controller with the pods' torque as feed-forward; the groups fighting an RCS overflow are trimmed.
        let tau_des = rate_torque(spec, w_target, w_b);
        let mut residual = sub(tau_des, tau_pods);
        let overflow = sub(
            residual,
            clamp_cw(residual, neg(spec.rcs_torque_max), spec.rcs_torque_max),
        );
        if overflow.y != 0.0 && body.trims {
            let overflow_y = f64::from(overflow.y);
            lam = yaw_trim_factor(overflow_y, &group_torque_y);
            if lam < 1.0 {
                for g in 0..GROUPS {
                    if is_trim_cause(group_torque_y[g], overflow_y) {
                        levels[g] *= lam;
                    }
                }
                tau_pods = pod_torque(body, &levels, &mut group_torque_y);
                residual = sub(tau_des, tau_pods);
            }
        }
        tau_rcs = clamp_cw(residual, neg(spec.rcs_torque_max), spec.rcs_torque_max);
        rate_target = w_target;
        if assist_on {
            pod_yaw_cmd = pod_yaw_command(spec, *pod_yaw);
        }
    } else {
        // Raw: the stick commands RCS torque directly.
        tau_rcs = mul_cw(mul_cw(cmd.rot, AXIS_SIGN), spec.rcs_torque_max);
    }
    // 5. Outputs.
    let mut pod_force = Vector3::ZERO;
    let mut thrust_sum = 0.0;
    for k in 0..body.nozzle_groups.len() {
        let g = body.nozzle_groups[k];
        let magnitude = levels[g] * group_thrust(spec, g);
        pod_force = add(
            pod_force,
            scale(neg(body.nozzle_exhausts[k]), magnitude as f32),
        );
        thrust_sum += magnitude.abs();
    }
    let mass_flow = if spec.exhaust_velocity > 0.0 {
        (thrust_sum + f64::from(length(rcs_force))) / spec.exhaust_velocity
    } else {
        0.0
    };
    ModelOut {
        levels,
        pod_force,
        tau_pods,
        rcs_force,
        tau_rcs,
        rate_target,
        trim: 1.0 - lam,
        pod_yaw_cmd,
        mass_flow,
        face_error,
        braking: cmd.brake,
        facing,
        tracking,
    }
}

fn group_thrust(spec: &Spec, group: usize) -> f64 {
    if group < 2 {
        spec.pod_main_thrust
    } else {
        spec.pod_retro_thrust
    }
}

// `FlightModel._pod_torque`: the groups' torque about the centre of mass, and each group's yaw part for the trim.
fn pod_torque(
    body: &Body,
    levels: &[f64; GROUPS],
    group_torque_y: &mut [f64; GROUPS],
) -> Vector3 {
    let mut total = Vector3::ZERO;
    for g in 0..GROUPS {
        let tau_g = scale(
            body.torque_axes[g],
            (levels[g] * group_thrust(&body.spec, g)) as f32,
        );
        group_torque_y[g] = f64::from(tau_g.y);
        total = add(total, tau_g);
    }
    total
}

// `FlightAssist.update_pod_yaw`: the smoothed pod-yaw command, one tick on.
fn update_pod_yaw(spec: &Spec, pod_yaw: &mut f64, cmd: &Cmd, dt: f64) {
    let raw = if cmd.brake {
        0.0
    } else {
        (cmd.levels[1] - cmd.levels[0]) + (cmd.levels[2] - cmd.levels[3])
    };
    let deadzone = clampf(spec.pod_yaw_deadzone, 0.0, 0.999);
    let shaped = signf(raw) * maxf(0.0, raw.abs() - deadzone) / (1.0 - deadzone);
    let target = clampf(shaped, -1.0, 1.0);
    let tau = spec.pod_yaw_smoothing_s;
    let mut alpha = 1.0;
    if tau > 0.0 && dt > 0.0 {
        alpha = 1.0 - libm::exp(-dt / tau);
    } else if dt <= 0.0 {
        alpha = 0.0;
    }
    (*pod_yaw) += (target - (*pod_yaw)) * alpha;
}

fn pod_yaw_command(spec: &Spec, smoothed: f64) -> f64 {
    spec.pod_yaw_gain * smoothed
}

// `FlightAssist.rate_torque`: the P rate controller's torque.
fn rate_torque(spec: &Spec, w_target: Vector3, w_b: Vector3) -> Vector3 {
    mul_cw(
        spec.inertia,
        scale(sub(w_target, w_b), spec.assist_gain_k as f32),
    )
}

fn turn_accel_max(spec: &Spec) -> f64 {
    let pitch = if spec.inertia.x > 0.0 {
        f64::from(spec.rcs_torque_max.x) / f64::from(spec.inertia.x)
    } else {
        0.0
    };
    let yaw = if spec.inertia.y > 0.0 {
        f64::from(spec.rcs_torque_max.y) / f64::from(spec.inertia.y)
    } else {
        0.0
    };
    maxf(0.0, minf(pitch, yaw))
}

// `FlightAssist.face_rate_target`: the rate that swings the nose onto `dir_b`, stoppable within RCS authority.
fn face_rate_target(spec: &Spec, dir_b: Vector3) -> Vector3 {
    let error = face_error_vector(dir_b);
    let angle = f64::from(length(error));
    if angle == 0.0 {
        return Vector3::ZERO;
    }
    let decel = FACE_DECEL_FRACTION * turn_accel_max(spec);
    let rate = minf(
        spec.assist_gain_k / 4.0 * angle,
        (2.0 * decel * angle).sqrt(),
    );
    let w = scale(div_s(error, angle as f32), rate as f32);
    let cap = spec.rate_max_rad;
    let mut s = 1.0;
    if f64::from(w.x.abs()) > f64::from(cap.x) {
        s = minf(s, f64::from(cap.x) / f64::from(w.x.abs()));
    }
    if f64::from(w.y.abs()) > f64::from(cap.y) {
        s = minf(s, f64::from(cap.y) / f64::from(w.y.abs()));
    }
    scale(w, s as f32)
}

// `FlightAssist.track_rate_target`: the face correction plus the rate the lead direction itself turns at.
fn track_rate_target(spec: &Spec, dir_b: Vector3, dir_rate_b: Vector3) -> Vector3 {
    let mut w = face_rate_target(spec, dir_b);
    w.x = (f64::from(w.x) + f64::from(dir_rate_b.x)) as f32;
    w.y = (f64::from(w.y) + f64::from(dir_rate_b.y)) as f32;
    let cap = spec.rate_max_rad;
    w.x = clampf(f64::from(w.x), -f64::from(cap.x), f64::from(cap.x)) as f32;
    w.y = clampf(f64::from(w.y), -f64::from(cap.y), f64::from(cap.y)) as f32;
    w
}

// `FlightAssist.face_error_vector`: the shortest rotation that puts the nose on `dir_b`; pitch and yaw only.
fn face_error_vector(dir_b: Vector3) -> Vector3 {
    if is_zero_approx(dir_b) {
        return Vector3::ZERO;
    }
    let d = normalized(dir_b);
    let axis = Vector3::new(d.y, -d.x, 0.0);
    let sine = f64::from(length(axis));
    let angle = libm::atan2(sine, f64::from(-d.z));
    if angle == 0.0 {
        return Vector3::ZERO;
    }
    if sine < 1e-9 {
        return Vector3::new(angle as f32, 0.0, 0.0);
    }
    scale(axis, (angle / sine) as f32)
}

// `FlightAssist.yaw_trim_factor`: how far the groups causing an RCS overflow are scaled down.
fn yaw_trim_factor(overflow_y: f64, group_torque_y: &[f64; GROUPS]) -> f64 {
    if overflow_y == 0.0 {
        return 1.0;
    }
    let mut cause_total = 0.0;
    for &t in group_torque_y {
        if is_trim_cause(t, overflow_y) {
            cause_total += t.abs();
        }
    }
    if cause_total <= 0.0 {
        return 1.0;
    }
    maxf(0.0, 1.0 - overflow_y.abs() / cause_total)
}

/// `FlightModel.trims`: whether shutting a side of this ship down helps a turn enough to do it. Where the engines barely turn the hull, it
/// only costs the thrust, and the engines blink as the turn starts and stops.
pub fn trims(spec: &Spec, torque_axes: &[Vector3; GROUPS]) -> bool {
    let least = TRIM_LEAST_SHARE * f64::from(spec.rcs_torque_max.y);
    (0..GROUPS).any(|g| f64::from(torque_axes[g].y).abs() * group_thrust(spec, g) >= least)
}

fn is_trim_cause(torque_y: f64, overflow_y: f64) -> bool {
    overflow_y != 0.0 && torque_y != 0.0 && signf(torque_y) == -signf(overflow_y)
}

// `SpeedGovernor.thrust_gain`: the share of the thrust that reaches the hull at this speed.
fn thrust_gain(speed: f64, limit: f64) -> f64 {
    if limit <= 0.0 {
        return 1.0;
    }
    let ratio = clampf(speed / limit, 0.0, 1.0);
    (1.0 - ratio * ratio).sqrt()
}

// `SpeedGovernor.assist_cap_correction`: cancels the part of the force that would speed the ship past the cap.
fn assist_cap_correction(force: Vector3, velocity: Vector3, cap: f64) -> Vector3 {
    if cap <= 0.0 {
        return Vector3::ZERO;
    }
    let speed = f64::from(length(velocity));
    if speed < cap {
        return Vector3::ZERO;
    }
    let heading = div_s(velocity, speed as f32);
    let along = f64::from(dot(force, heading));
    if along <= 0.0 {
        return Vector3::ZERO;
    }
    scale(neg(heading), along as f32)
}

// `FlightModel._level_of`: a vector as a share of its per-axis limit.
fn level_of(value: Vector3, limit: Vector3) -> Vector3 {
    let part = |v: f32, l: f32| {
        if l > 0.0 {
            (f64::from(v) / f64::from(l)) as f32
        } else {
            0.0
        }
    };
    Vector3::new(
        part(value.x, limit.x),
        part(value.y, limit.y),
        part(value.z, limit.z),
    )
}
