//! A mount with moving parts: one that stows behind its doors and deploys, turns only so far to each side, fires from several
//! barrels in volleys, or charges before each shot. A mount without a rig is the plain turret it always was, and none of this
//! runs for it. No engine type in this file but the maths builtins.
use std::f64::consts::FRAC_PI_2;

use godot::builtin::Vector3;

use super::{Frame, TIME_EPSILON_S, wrap};
use crate::v3::{add, cross, dot, normalized, scale, sub};

/// The most heads a mount turns as one (the twin turret's two) and the most barrels a head carries.
pub const MAX_HEADS: usize = 2;
pub const MAX_MUZZLES: usize = 4;
/// A stowing mount slews to its rest at least this fast, rad/s, whatever its gun's own rate.
pub const STOW_SLEW_RAD_S: f64 = 1.2;
// How near its rest a mount must be before it may fold away, rad.
const AT_REST_RAD: f64 = 1e-4;
// A convergence point nearer than this many barrel lengths leaves the bolts parallel.
const CONVERGE_MIN_M: f64 = 30.0;

/// What a mount's rig adds to it, set when its model is known.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Rig {
    /// Deployment: the share deployed (0 stowed, 1 ready), the share a second it moves (0 for a mount that never stows), and
    /// whether it is wanted out.
    pub deploy: f64,
    pub deploy_rate: f64,
    pub want: bool,
    /// The barrels' elevation while stowed, and the share of the deployment at which they begin to swing down to the rest.
    pub park_elevation: f64,
    pub unpark_at: f64,
    /// How far the mount turns to each side of its rest (infinite: all round) and how high its barrels lift.
    pub traverse: f64,
    pub max_elevation: f64,
    /// The heads' pivots in the mount's frame (Godot axes), the trunnion in each head's yaw frame and the muzzles in its pitch
    /// frame, in firing order. No muzzle: the gun fires down its axis from its barrel's tip.
    pub heads: [Vector3; MAX_HEADS],
    pub head_count: usize,
    pub trunnion: Vector3,
    pub muzzles: [Vector3; MAX_MUZZLES],
    pub muzzle_count: usize,
    /// How many barrels of each head fire together, and the barrel next in turn.
    pub volley: usize,
    pub next: usize,
    /// How long the gun charges before each shot, s, and when the charge under way began (none: not a number).
    pub charge_s: f64,
    pub charge_from: f64,
    /// The elevation the barrels rest at when it is higher than the base's level or its arc's floor (none: negative infinity),
    /// rad: a mount leaning on a slope can rest pointing at its body's zenith.
    pub rest_elevation: f64,
}

impl Default for Rig {
    fn default() -> Self {
        Self {
            deploy: 1.0,
            deploy_rate: 0.0,
            want: true,
            park_elevation: 0.0,
            unpark_at: 0.0,
            traverse: f64::INFINITY,
            max_elevation: FRAC_PI_2,
            heads: [Vector3::ZERO; MAX_HEADS],
            head_count: 1,
            trunnion: Vector3::ZERO,
            muzzles: [Vector3::ZERO; MAX_MUZZLES],
            muzzle_count: 0,
            volley: 1,
            next: 0,
            charge_s: 0.0,
            charge_from: f64::NAN,
            rest_elevation: f64::NEG_INFINITY,
        }
    }
}

/// What one tick of a mount's deployment asks of it.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Deploy {
    /// Out and wanted out: it picks, aims and fires.
    Ready,
    /// Not ready: it holds no target and shows these angles.
    Pose(f64, f64),
}

impl Rig {
    /// Whether the mount may pick and fire: out, and wanted out.
    pub fn ready(&self) -> bool {
        self.deploy_rate <= 0.0 || (self.want && self.deploy >= 1.0)
    }

    /// Whether the mount turns or lifts only so far.
    pub fn limited(&self) -> bool {
        self.traverse.is_finite() || self.max_elevation < FRAC_PI_2
    }

    /// Sets the deployment: `deploy_s` from stowed to ready (0 or less: the mount never stows), the parked elevation and when
    /// the barrels leave it, and where it starts.
    pub fn set_deploy(&mut self, deploy_s: f64, park_elevation: f64, unpark_at: f64, deployed: bool) {
        self.deploy_rate = if deploy_s > 0.0 { 1.0 / deploy_s } else { 0.0 };
        self.park_elevation = park_elevation;
        self.unpark_at = unpark_at.clamp(0.0, 0.99);
        self.want = deployed || self.deploy_rate <= 0.0;
        self.deploy = if self.want { 1.0 } else { 0.0 };
        self.charge_from = f64::NAN;
    }

    /// The barrels' elevation at the deployment as it stands: parked until `unpark_at`, then eased down to `rest`.
    pub fn deploy_elevation(&self, rest: f64) -> f64 {
        let share = ((self.deploy - self.unpark_at) / (1.0 - self.unpark_at)).clamp(0.0, 1.0);
        let eased = share * share * (3.0 - 2.0 * share);
        self.park_elevation + (rest - self.park_elevation) * eased
    }

    /// One tick of the deployment for a mount at `azimuth` and `elevation`: a mount wanted out comes out; one wanted in first
    /// slews back to its rest (azimuth 0, elevation `rest`, by at most the steps given) and then folds away.
    pub fn deploy_tick(&mut self, azimuth: f64, elevation: f64, rest: f64, traverse_step: f64, elevation_step: f64, delta: f64) -> Deploy {
        if self.deploy_rate <= 0.0 {
            return Deploy::Ready;
        }
        if self.want {
            if self.deploy >= 1.0 {
                return Deploy::Ready;
            }
            self.deploy = (self.deploy + self.deploy_rate * delta).min(1.0);
            self.charge_from = f64::NAN;
            return Deploy::Pose(0.0, self.deploy_elevation(rest));
        }
        self.charge_from = f64::NAN;
        if self.deploy >= 1.0 && (azimuth.abs() > AT_REST_RAD || (elevation - rest).abs() > AT_REST_RAD) {
            // Straight back to the rest, never the other way round: a limited mount cannot cross its dead side.
            let turn = (-azimuth).clamp(-traverse_step, traverse_step);
            let lift = (rest - elevation).clamp(-elevation_step, elevation_step);
            return Deploy::Pose(azimuth + turn, elevation + lift);
        }
        self.deploy = (self.deploy - self.deploy_rate * delta).max(0.0);
        Deploy::Pose(0.0, self.deploy_elevation(rest))
    }

    /// Drops the charge under way (the gate shut).
    pub fn hold(&mut self) {
        self.charge_from = f64::NAN;
    }

    /// The trigger on a gun whose gate is open but for its time: a gun that charges begins `charge_s` before it is ready
    /// (`ready_at`), so its cadence is its own, and fires once both have passed. True when the shot goes now.
    pub fn pull(&mut self, ready_at: f64, now_s: f64) -> bool {
        if self.charge_s <= 0.0 {
            return now_s + TIME_EPSILON_S >= ready_at;
        }
        if self.charge_from.is_nan() {
            if now_s + TIME_EPSILON_S >= ready_at - self.charge_s {
                self.charge_from = now_s;
            }
            return false;
        }
        if now_s + TIME_EPSILON_S >= ready_at && now_s + TIME_EPSILON_S >= self.charge_from + self.charge_s {
            self.charge_from = f64::NAN;
            return true;
        }
        false
    }

    /// How far the charge under way has come at `now_s`, 0 to 1 (0 with none).
    pub fn charge(&self, now_s: f64) -> f64 {
        if self.charge_s <= 0.0 || self.charge_from.is_nan() {
            return 0.0;
        }
        ((now_s - self.charge_from) / self.charge_s).clamp(0.0, 1.0)
    }

    /// Sets the barrels: at most `MAX_HEADS` heads and `MAX_MUZZLES` muzzles a head; no head is one at the mount's pivot.
    pub fn set_barrels(&mut self, heads: &[Vector3], trunnion: Vector3, muzzles: &[Vector3]) {
        self.heads = [Vector3::ZERO; MAX_HEADS];
        self.head_count = heads.len().clamp(1, MAX_HEADS);
        for (k, h) in heads.iter().take(MAX_HEADS).enumerate() {
            self.heads[k] = *h;
        }
        self.trunnion = trunnion;
        self.muzzles = [Vector3::ZERO; MAX_MUZZLES];
        self.muzzle_count = muzzles.len().min(MAX_MUZZLES);
        for (k, m) in muzzles.iter().take(MAX_MUZZLES).enumerate() {
            self.muzzles[k] = *m;
        }
        self.volley = self.volley.clamp(1, self.muzzle_count.max(1));
        self.next = 0;
    }

    /// The barrels of one volley, in turn (`volley` of them from the one next up, round the head), which then moves on.
    pub fn take_volley(&mut self) -> ([usize; MAX_MUZZLES], usize) {
        let mut out = [0; MAX_MUZZLES];
        let n = self.volley.clamp(1, self.muzzle_count.max(1));
        for (k, slot) in out.iter_mut().enumerate().take(n) {
            *slot = (self.next + k) % self.muzzle_count.max(1);
        }
        self.next = (self.next + n) % self.muzzle_count.max(1);
        (out, n)
    }
}

/// When a rigged gun that fired at `now` may fire again, given `next` counted from this tick: a gun that fired on the first
/// tick it could (it was due within the last `delta`) counts from when it was due instead, so its rate of fire is its
/// interval and not the next whole number of ticks.
pub fn on_cadence(next: f64, due: f64, now: f64, delta: f64) -> f64 {
    let late = now - due;
    if (0.0..delta).contains(&late) { next - late } else { next }
}

/// The frame of one head of a mount: the mount's own, its pivot moved to the head's place (`head` in the mount's Godot axes:
/// x opposite the frame's side, y its up, z opposite its forward).
pub fn head_frame(f: &Frame, head: Vector3) -> Frame {
    let moved = add(scale(f.side, -head.x), add(scale(f.up, head.y), scale(f.forward, -head.z)));
    Frame {
        pivot: add(f.pivot, moved),
        up: f.up,
        forward: f.forward,
        side: f.side,
    }
}

/// A bolt's line from a muzzle: toward the point `lead_range_m` down the gun's `axis` from its `pivot`, so every barrel's bolt
/// meets there; down the axis itself when that point is too near to turn a bolt onto.
pub fn converged(pivot: Vector3, axis: Vector3, lead_range_m: f64, muzzle: Vector3) -> Vector3 {
    if lead_range_m < CONVERGE_MIN_M {
        return axis;
    }
    normalized(sub(add(pivot, scale(axis, lead_range_m as f32)), muzzle))
}

/// One step of a limited mount's slew: the azimuth held within `traverse` of its rest and moved straight toward the wanted
/// one (never across the dead side), the elevation within `min_elevation` and `max_elevation`.
pub fn slew_limited(
    azimuth: f64,
    elevation: f64,
    want_azimuth: f64,
    want_elevation: f64,
    min_elevation: f64,
    rig: &Rig,
    traverse_step: f64,
    elevation_step: f64,
) -> (f64, f64) {
    let top = rig.max_elevation.min(FRAC_PI_2);
    let (az, turn_to) = if rig.traverse.is_finite() {
        let limit = rig.traverse.max(0.0);
        (azimuth.clamp(-limit, limit), wrap(want_azimuth).clamp(-limit, limit))
    } else {
        (azimuth, azimuth + wrap(want_azimuth - azimuth))
    };
    let turn = (turn_to - az).clamp(-traverse_step, traverse_step);
    let lift_to = want_elevation.clamp(min_elevation, top);
    let lift = (lift_to - elevation).clamp(-elevation_step, elevation_step);
    let turned = if rig.traverse.is_finite() { az + turn } else { wrap(az + turn) };
    (turned, (elevation + lift).clamp(min_elevation, top))
}

/// Whether a limited mount can lay its barrels on a wanted azimuth and elevation.
pub fn within(rig: &Rig, min_elevation: f64, want_azimuth: f64, want_elevation: f64) -> bool {
    want_elevation >= min_elevation && want_elevation <= rig.max_elevation && wrap(want_azimuth).abs() <= rig.traverse
}

/// What a limited mount's pick needs beside the mount: its rest direction in its body's frame and how far it turns and lifts.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Limits {
    pub forward: Vector3,
    pub traverse: f64,
    pub max_elevation: f64,
}

impl Limits {
    /// Whether the direction `toward` (World) lies inside the limits of a mount whose axes in the World are `up` and
    /// `forward`; the arc's floor is the caller's test.
    pub fn holds(&self, up: Vector3, forward: Vector3, toward: Vector3) -> bool {
        let side = cross(up, forward);
        let azimuth = libm::atan2(f64::from(dot(toward, side)), f64::from(dot(toward, forward)));
        let elevation = libm::asin(f64::from(dot(toward, up)).clamp(-1.0, 1.0));
        azimuth.abs() <= self.traverse && elevation <= self.max_elevation
    }
}

#[cfg(test)]
mod tests;
