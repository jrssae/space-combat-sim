//! A capital ship's helm (M10-T16, Q70; it was T07's GDScript `CapitalHelm`): it holds a heading and a wanted velocity and
//! gives the flight step the command a pilot would. One per ship (it remembers a flip under way); stepped every tick on the
//! main thread from the core's rows, so the brain (5 Hz, in the AI job) only moves its heading and velocity.
//!
//! - A gravitic hull, or a reaction hull with retros, keeps its bow on the heading and pushes along every axis it has.
//! - A hull whose retros are weak (`weak_retros`: maneuvering thrust, about a tenth of the mains) flips just as one with
//!   none does, and they push back while it turns onto its burn. Told to hold steady (in gun range, `capital_brain::steady`) it keeps its
//!   bow and slows on them alone.
//! - A reaction hull with no retros cannot push backward: when it must slow along its heading by more than `FLIP_ENTER_MPS`
//!   it turns toward the velocity change, burns its mains, and turns back to its heading once the change is met.
//! - Turns are paced so the hull can stop on the heading with the torque it has (a 300 m hull turns slowly and must not
//!   swing past). A half turn is flown as a turn about the hull's own up, not a loop over its back.
//! - It keeps the hull level, its top on the World's up, unless told another top (an attitude that brings a flank's mounts to
//!   bear), so no turn leaves it rolled.
//! - A detour round rocks (`capital_brain::rocks`, Q148) stands in for its heading and velocity while it lasts; the brain
//!   renews it at every think, so one it no longer renews runs out by itself.
//!
//! Engine-free (the guard in test_sim_core reads this file): plain numbers in and out.
use godot::builtin::{Basis, Vector3};

use crate::brain_maths::{self, Capability, FlightCmd};
use crate::v3::{UP, col_a, col_c, dot, length, length_squared, maxf, minf, neg, normalized, scale, sub, xform_inv};

pub mod post;

/// Mid-flip below this much velocity change left, m/s, the helm turns back; above `FLIP_ENTER_MPS` aft it starts a flip.
/// It is where the mains go quiet (`seek` coasts below it): lower, a flip would end with the bow left on its burn for good.
/// `FLIP_EXIT_T07_MPS` is the recorded helm's, kept for its parity probe.
pub const FLIP_EXIT_MPS: f64 = brain_maths::COAST_BELOW_MPS;
pub const FLIP_EXIT_T07_MPS: f64 = 0.5;
pub const FLIP_ENTER_MPS: f64 = 3.0;
/// The velocity error is met in about this long at full thrust, s: gentle, as a big hull's helm is.
pub const HORIZON_S: f64 = 4.0;
/// The share of the turn rate a hull could still stop from that the helm asks for.
pub const TURN_MARGIN: f64 = 0.7;

/// What a hull's helm steers: its drive and what the drive can do.
#[derive(Clone, Copy, Debug, Default)]
pub struct HelmSpec {
    pub gravitic: bool,
    pub retros: bool,
    /// Its retros are too weak to brake on alone: it flips to brake (`retros` is off), and they help only in a flip.
    pub weak_retros: bool,
    pub cap: Capability,
}

/// What the helm is told and what it remembers: the way the bow should point (World, unit; zero holds the bow where it is),
/// the velocity to hold (World frame, m/s), the way the ship's top should face (World, unit; zero: level, M10-T16: an attitude
/// that brings a flank's mounts to bear), whether it levels the hull at all (`level`: every ship's helm; off only for the parity
/// probe of T07's helm, which never rolled and kept its own flip rule), and whether a hull with no retros is turned to burn
/// against its motion.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Helm {
    pub heading: Vector3,
    pub velocity: Vector3,
    pub up: Vector3,
    /// Besides levelling the hull, this picks the flip rule in `command`: off is the recorded helm's (measured along the
    /// bow as it lies, a lower exit speed). A change to what `level` means changes how a hull brakes with it.
    pub level: bool,
    pub flipping: bool,
    /// It keeps its bow on its heading and slows on its thrusters, weak as they are (not on a detour).
    pub steady: bool,
    /// The way round the rocks ahead: a heading and a velocity (World frame) flown in place of the told ones, the hull kept
    /// level, until the helm's tick count passes `detour_until`.
    pub detour: Option<(Vector3, Vector3)>,
    pub detour_until: i64,
    /// The place it keeps, for a hull that has one: its velocity is the way back there (`keep_post`).
    pub post: Option<post::Post>,
}

impl Helm {
    /// Takes the velocity that brings a hull on a post back to its place; any other hull's helm is left as it is.
    pub fn keep_post(&mut self, spec: &HelmSpec, position: Vector3, origin: [f64; 3], rest: Vector3) {
        if let Some(post) = self.post {
            self.velocity = post.way_home(&spec.cap, position, origin, rest);
        }
    }

    /// Drops a detour its brain did not renew by tick `age` (a ship gone to the tier, a brain that stopped thinking).
    pub fn expire(&mut self, age: i64) {
        if self.detour.is_some() && age > self.detour_until {
            self.detour = None;
        }
    }
}

/// The bow within this of dead astern (cosine) turns about the hull's own up: a half turn is a turn, not a loop.
const HALF_TURN_COS: f32 = -0.98;
/// A bow within this of the World's up or down (cosine of the angle) has no level to hold.
const NO_LEVEL_COS: f32 = 0.95;

/// This tick's command for a hull at `basis` moving at `current` (World frame); the flip state moves on in `helm`.
pub fn command(spec: &HelmSpec, helm: &mut Helm, basis: &Basis, current: Vector3) -> FlightCmd {
    let mut cmd = FlightCmd::default();
    let (heading, velocity) = helm.detour.unwrap_or((helm.heading, helm.velocity));
    let dv = sub(velocity, current);
    let nose = neg(col_c(basis));
    let held = if f64::from(length_squared(heading)) > 1e-12 { heading } else { nose };
    // What its mains cannot give with the bow where it is told to lie: the slowing along that heading. (Measured along the
    // bow as it lies now, a hull told to come about and run would turn onto the burn and only later onto its heading.) The
    // recorded helm (`level` off) measured it along the bow as it lay and ended its flip lower.
    let (along, exit_mps) = if helm.level { (held, FLIP_EXIT_MPS) } else { (nose, FLIP_EXIT_T07_MPS) };
    let aft_need = -f64::from(dot(dv, along));
    let steady = helm.steady && spec.weak_retros && helm.detour.is_none();
    if spec.retros || steady {
        helm.flipping = false;
    } else if helm.flipping {
        helm.flipping = f64::from(length(dv)) > exit_mps && (aft_need > 0.0 || !helm.level);
    } else {
        helm.flipping = aft_need > FLIP_ENTER_MPS;
    }
    let face = if helm.flipping { dv } else { held };
    cmd.rot = turn(spec, basis, face, helm.level);
    if !helm.flipping
        && let Some(up) = top_wanted(helm, nose)
    {
        cmd.rot.z = roll(spec, basis, up) as f32;
    }
    let coast = if helm.post.is_some() { post::FINE_MPS } else { brain_maths::COAST_BELOW_MPS };
    let mut seek = brain_maths::seek_down_to(current, velocity, basis, &spec.cap, HORIZON_S, !helm.flipping, coast);
    if !(spec.retros || spec.weak_retros && (helm.flipping || steady)) {
        seek.retro = 0.0;
    }
    brain_maths::apply_seek(&mut cmd, &seek);
    cmd
}

/// How far behind a heading that swings round at `rate` rad/s the bow trails once it follows (rad): the angle at which `turn`
/// asks for that rate. A heading led by as much keeps the bow on what it follows.
pub fn trails_by(spec: &HelmSpec, rate: f64) -> f64 {
    let alpha = minf(f64::from(spec.cap.alpha_max.x), f64::from(spec.cap.alpha_max.y));
    maxf(rate / brain_maths::K_FACE, rate * rate / (2.0 * TURN_MARGIN * TURN_MARGIN * maxf(alpha, 1e-9)))
}

// The top the hull should roll onto: the one it is told (not on a detour), else level (the World's up square to the bow);
// none when it does not level or its bow points along the World's up.
fn top_wanted(helm: &Helm, nose: Vector3) -> Option<Vector3> {
    if helm.detour.is_none() && f64::from(length_squared(helm.up)) > 1e-12 {
        return Some(helm.up);
    }
    if !helm.level || dot(nose, UP).abs() > NO_LEVEL_COS {
        return None;
    }
    Some(normalized(sub(UP, scale(nose, dot(nose, UP)))))
}

// Pilot `rot` toward `direction`, slowed so the hull can stop on it with the torque it has. Dead astern a levelling helm
// turns toward its own right first (about its own up), so a half turn keeps it level.
fn turn(spec: &HelmSpec, basis: &Basis, direction: Vector3, level: bool) -> Vector3 {
    let direction = if level && dot(normalized(direction), neg(col_c(basis))) < HALF_TURN_COS {
        col_a(basis)
    } else {
        direction
    };
    let angle = brain_maths::angle_to(basis, direction);
    if angle < 1e-6 {
        return Vector3::ZERO;
    }
    let cap = &spec.cap;
    let alpha = minf(f64::from(cap.alpha_max.x), f64::from(cap.alpha_max.y));
    let gain = minf(brain_maths::K_FACE, TURN_MARGIN * (2.0 * maxf(alpha, 1e-9) / angle).sqrt());
    brain_maths::face(basis, direction, cap.rate_max, gain)
}

// Pilot roll toward `up`, slowed as a turn is so the hull can stop on it.
fn roll(spec: &HelmSpec, basis: &Basis, up: Vector3) -> f64 {
    let u_b = xform_inv(basis, up);
    let angle = libm::atan2(f64::from(u_b.x), f64::from(u_b.y)).abs();
    if angle < 1e-6 {
        return 0.0;
    }
    let alpha = f64::from(spec.cap.alpha_max.z);
    let gain = minf(brain_maths::K_FACE, TURN_MARGIN * (2.0 * maxf(alpha, 1e-9) / angle).sqrt());
    brain_maths::align_roll(basis, up, spec.cap.rate_max, gain)
}

#[cfg(test)]
mod tests;
