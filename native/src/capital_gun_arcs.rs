//! Guns that turn on their ship: through an arc to one side of it, as a capital's swivel and hinged pairs do, or all the way
//! round, as a turret does. How far round they turn, how far they tilt away from their base (and below level, where they may),
//! where they rest, and the rule two neighbors share so they never swing into each other. A mount with an arc aims in the arc's own frame (its `axis` the turning axis, azimuth 0 the arc's middle); a mount
//! without one never runs any of this. No engine type in this file but the maths builtins, and nothing allocated per tick.
use std::f64::consts::{FRAC_PI_2, PI, TAU};

use godot::builtin::Vector3;

use crate::capital_gun_kernels::Mount;
use crate::turret_kernels::{Aim, Frame, Gun, aim_by, angles_of, rig};

/// A neighbor turns past abeam toward the other only while the other stays at least `keep_off` off its own way back.
const ABEAM: f64 = FRAC_PI_2;
/// A gun with nothing to aim at keeps its pose this long, s, then goes back to its rest, no faster than this, rad/s: at rest a
/// pair is clear of its neighbor, so an idle one never keeps the other from its target.
const IDLE_S: f64 = 2.0;
const REST_RATE_RAD_S: f64 = 0.35;
/// A battery starts to turn to its next shot this long before it can fire, s, and fires once laid this near its lead, rad.
pub const AIM_AHEAD_S: f64 = 0.25;
pub const LAID_RAD: f64 = 0.035;
// An angle this close to a limit counts as on it, rad.
const EDGE_RAD: f64 = 1e-9;

/// One mount's arc, in its own frame (azimuth from the arc's middle, elevation from the plane square to the turning axis).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Arc {
    /// How far it turns to each side of the arc's middle, and how high it tilts (the floor is the mount's `min_elevation`), rad.
    pub half: f64,
    pub max_elevation: f64,
    /// The azimuth it rests at, level.
    pub rest: f64,
    /// The mount it shares the air with (an index in the same rows), if any, and the azimuth of the way to it.
    pub neighbor: Option<usize>,
    pub toward: f64,
    /// While one of the two is past abeam toward the other, the other keeps this far off its own way to it; within `near`
    /// of that way a mount tilts at least `near_tilt`. Rad.
    pub keep_off: f64,
    pub near: f64,
    pub near_tilt: f64,
    /// How far off its way to its neighbor it must keep this tick (`refresh`).
    pub least: f64,
    /// Where a battery wants its barrels this tick (a gun lays itself as it aims), and how long it has had nothing to aim at, s.
    pub want: Option<(f64, f64)>,
    pub idle_s: f64,
}

impl Arc {
    /// An arc turning `half` each side of its middle, tilting up to `max_elevation` and resting at `rest`, with no neighbor.
    pub fn new(half: f64, max_elevation: f64, rest: f64) -> Arc {
        let half = half.clamp(0.0, PI);
        Arc {
            half,
            max_elevation: max_elevation.clamp(-FRAC_PI_2, FRAC_PI_2),
            rest: wrap(rest).clamp(-half, half),
            neighbor: None,
            toward: 0.0,
            keep_off: 0.0,
            near: 0.0,
            near_tilt: 0.0,
            least: 0.0,
            want: None,
            idle_s: 0.0,
        }
    }

    /// Whether it turns all the way round, with no end to stop at: it then takes the shorter way to its target.
    pub fn round(&self) -> bool {
        self.half >= PI - EDGE_RAD
    }

    /// How far azimuth `azimuth` is off the way to the neighbor, rad (0 to pi).
    pub fn off(&self, azimuth: f64) -> f64 {
        wrap(azimuth - self.toward).abs()
    }

    /// How far off its way to the neighbor this mount must keep, given how far off its own way the neighbor is (`other_off`,
    /// none: no neighbor): past abeam toward it is allowed only while the neighbor keeps `keep_off` away, and a neighbor
    /// already past abeam keeps this one `keep_off` away.
    pub fn least_off(&self, other_off: Option<f64>) -> f64 {
        match other_off {
            Some(o) if o < ABEAM - EDGE_RAD => self.keep_off,
            Some(o) if o < self.keep_off - EDGE_RAD => ABEAM,
            _ => 0.0,
        }
    }

    /// Whether the barrels may lie at `azimuth` and `elevation` now.
    pub fn allows(&self, azimuth: f64, elevation: f64, min_elevation: f64) -> bool {
        let off = self.off(azimuth);
        wrap(azimuth).abs() <= self.half + EDGE_RAD
            && elevation >= min_elevation - EDGE_RAD
            && elevation <= self.max_elevation + EDGE_RAD
            && off >= self.least - EDGE_RAD
            && (!self.crowded(azimuth) || elevation >= self.near_tilt - EDGE_RAD)
    }

    /// The allowed angles nearest to the wanted ones: inside the arc, off the neighbor's way, and beside that way either raised
    /// or turned out of it, whichever is less.
    pub fn nearest(&self, want_azimuth: f64, want_elevation: f64, min_elevation: f64) -> (f64, f64) {
        let mut azimuth = wrap(want_azimuth).clamp(-self.half, self.half);
        if self.off(azimuth) < self.least {
            azimuth = self.away(azimuth, self.least);
        }
        let elevation = want_elevation.clamp(min_elevation, self.max_elevation.max(min_elevation));
        if !self.crowded(azimuth) || elevation >= self.near_tilt {
            return (azimuth, elevation);
        }
        let want = (want_azimuth, want_elevation);
        let (raised, turned) = ((azimuth, self.near_tilt), (self.away(azimuth, self.near), elevation));
        if between(raised, want) <= between(turned, want) { raised } else { turned }
    }

    /// Whether the barrels can come within `slack` rad of the wanted angles now.
    pub fn reaches(&self, want_azimuth: f64, want_elevation: f64, min_elevation: f64, slack: f64) -> bool {
        between(self.nearest(want_azimuth, want_elevation, min_elevation), (want_azimuth, want_elevation)) <= slack.max(EDGE_RAD)
    }

    /// `reaches` for the World direction `toward` from the pivot of a mount standing in `f`.
    pub fn bears(&self, f: &Frame, toward: Vector3, min_elevation: f64, slack: f64) -> bool {
        let (azimuth, elevation) = angles_of(f, toward);
        self.reaches(azimuth, elevation, min_elevation, slack)
    }

    /// One step of the slew from `azimuth`, `elevation` toward the allowed angles nearest to the wanted ones. Beside its
    /// neighbor's way it is always raised: it waits there until it is, and lowers no further until it has turned out.
    #[allow(clippy::too_many_arguments)]
    pub fn lay(
        &self,
        azimuth: f64,
        elevation: f64,
        want_azimuth: f64,
        want_elevation: f64,
        min_elevation: f64,
        traverse_step: f64,
        elevation_step: f64,
    ) -> (f64, f64) {
        let (to_azimuth, to_elevation) = self.nearest(want_azimuth, want_elevation, min_elevation);
        let limits = rig::Rig {
            traverse: if self.round() { f64::INFINITY } else { self.half },
            max_elevation: self.max_elevation,
            ..rig::Rig::default()
        };
        let (mut az, mut el) = rig::slew_limited(
            azimuth,
            elevation,
            to_azimuth,
            to_elevation,
            min_elevation,
            &limits,
            traverse_step,
            elevation_step,
        );
        if self.crowded(az) && el < self.near_tilt - EDGE_RAD {
            if self.crowded(azimuth) {
                el = el.max(self.near_tilt.min(elevation));
            } else {
                az = self.away(az, self.near);
            }
        }
        (az, el)
    }

    // Whether `azimuth` lies beside the way to the neighbor, where the barrels must be raised.
    fn crowded(&self, azimuth: f64) -> bool {
        self.neighbor.is_some() && self.off(azimuth) < self.near - EDGE_RAD
    }

    // The azimuth `off` away from the way to the neighbor, on the side of the arc's middle (for a way along the middle, on the
    // side `azimuth` lies on).
    fn away(&self, azimuth: f64, off: f64) -> f64 {
        let side = if self.toward.abs() > EDGE_RAD {
            -self.toward.signum()
        } else if azimuth >= 0.0 {
            1.0
        } else {
            -1.0
        };
        wrap(self.toward + side * off).clamp(-self.half, self.half)
    }
}

/// Reads where mount `i`'s neighbor points now into its arc's `least`; nothing for a mount without an arc.
pub fn refresh(mounts: &mut [Mount], i: usize) {
    let Some(arc) = mounts.get(i).and_then(|m| m.arc) else {
        return;
    };
    let other = arc.neighbor.and_then(|k| mounts.get(k)).and_then(|n| n.arc.map(|a| a.off(n.azimuth)));
    if let Some(a) = mounts[i].arc.as_mut() {
        a.least = a.least_off(other);
    }
}

/// The turret kernels' aim for a gun on an arc: it slews inside the arc, by its neighbor's rule, and its gate opens when its
/// barrels point at the lead.
#[allow(clippy::too_many_arguments)]
pub fn aim(arc: &Arc, m: &Mount, f: &Frame, ship_velocity: Vector3, gun: &Gun, at: Vector3, velocity: Vector3, dt: f64) -> Aim {
    let (turn, lift) = (gun.traverse_rad_s * dt, gun.elevation_rad_s * dt);
    aim_by(f, ship_velocity, gun, at, velocity, |want_azimuth, want_elevation| {
        let (azimuth, elevation) = arc.lay(m.azimuth, m.elevation, want_azimuth, want_elevation, m.min_elevation, turn, lift);
        (azimuth, elevation, true)
    })
}

/// One tick of a mount on an arc that is not aiming as a gun does: a battery turns to where it wants its barrels, and one with
/// nothing to aim at goes back to its rest, level, after a while.
pub fn idle(m: &mut Mount, dt: f64) {
    let Some(mut arc) = m.arc else {
        return;
    };
    let (traverse, lift) = (m.spec.traverse_rad_s, m.spec.elevation_rad_s);
    if let Some((azimuth, elevation)) = arc.want.take() {
        arc.idle_s = 0.0;
        (m.azimuth, m.elevation) = arc.lay(m.azimuth, m.elevation, azimuth, elevation, m.min_elevation, traverse * dt, lift * dt);
    } else if arc.idle_s < IDLE_S {
        arc.idle_s += dt;
    } else {
        let (turn, raise) = (traverse.min(REST_RATE_RAD_S) * dt, lift.min(REST_RATE_RAD_S) * dt);
        (m.azimuth, m.elevation) = arc.lay(m.azimuth, m.elevation, arc.rest, 0.0, m.min_elevation, turn, raise);
    }
    m.arc = Some(arc);
}

/// The neighbors' indices once the mounts at `gone` (ascending) have left the rows, the rest keeping their order.
pub fn renumber(mounts: &mut [Mount], gone: &[usize]) {
    if gone.is_empty() {
        return;
    }
    for arc in mounts.iter_mut().filter_map(|m| m.arc.as_mut()) {
        arc.neighbor = arc.neighbor.filter(|k| !gone.contains(k)).map(|k| k - gone.iter().filter(|&&g| g < k).count());
    }
}

/// The angle between two poses (azimuth, elevation), rad.
pub fn between(a: (f64, f64), b: (f64, f64)) -> f64 {
    let (turn, lift) = (wrap(a.0 - b.0), a.1 - b.1);
    // The haversine: exact for equal poses and good for small angles.
    let (st, sl) = (libm::sin(0.5 * turn), libm::sin(0.5 * lift));
    let h = sl * sl + libm::cos(a.1) * libm::cos(b.1) * st * st;
    2.0 * libm::asin(libm::sqrt(h.clamp(0.0, 1.0)))
}

/// An angle brought into (-pi, pi], as the turret kernels wrap theirs.
pub fn wrap(angle: f64) -> f64 {
    let mut a = angle % TAU;
    if a > PI {
        a -= TAU;
    } else if a <= -PI {
        a += TAU;
    }
    a
}

#[cfg(test)]
mod tests;
