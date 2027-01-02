//! Guns that turn on their ship: through an arc to one side of it, as a capital's swivel and hinged pairs do, or all the way
//! round, as a turret does. How far round they turn, how far they tilt away from their base (and below level, where they may),
//! where they rest, and the rule two neighbors share so they never swing into each other. A mount with an arc aims in the arc's own frame (its `axis` the turning axis, azimuth 0 the arc's middle); a mount
//! without one never runs any of this. A gun on a hinge that cannot turn at all (`Mount::hinged`) lays its tilt here and leaves the rest
//! to its ship's helm. No engine type in this file but the maths builtins, and nothing allocated per tick.
use std::f64::consts::{FRAC_PI_2, PI, TAU};

use godot::builtin::{Basis, Vector3};

use crate::capital_gun_kernels::Mount;
use crate::turret_kernels::{Aim, Frame, Gun, aim_by, angles_of, direction_of, frame, rig};
use crate::v3::{normalized, xform};

/// A neighbor turns past abeam toward the other only while the other stays at least `keep_off` off its own way back.
const ABEAM: f64 = FRAC_PI_2;
/// A gun with nothing to aim at keeps its pose this long, s, then goes back to its rest, no faster than this, rad/s: at rest a
/// pair is clear of its neighbor, so an idle one never keeps the other from its target.
const IDLE_S: f64 = 2.0;
const REST_RATE_RAD_S: f64 = 0.35;
/// A hinged gun holds a target this far outside its swing, rad, so its ship's helm can bring it onto the line.
pub const HELM_RAD: f64 = 25.0 * PI / 180.0;
/// A battery starts to turn to its next shot this long before it can fire, s, and fires once laid this near its lead, rad.
pub const AIM_AHEAD_S: f64 = 0.25;
pub const LAID_RAD: f64 = 0.035;
// An angle this close to a limit counts as on it, rad.
const EDGE_RAD: f64 = 1e-9;
/// The most points an arc's floor is given by.
pub const FLOOR_POINTS: usize = 12;

/// How low a mount may tilt by where it points, where its own hull is in the way of some bearings more than of others: (azimuth,
/// elevation) points, the azimuths rising, straight lines between them. Without points the mount's lowest tilt holds everywhere.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Floor {
    points: [(f64, f64); FLOOR_POINTS],
    count: usize,
}

impl Floor {
    /// The floor through `points` (rad, in any order); None for more than it holds.
    pub fn new(points: &[(f64, f64)]) -> Option<Floor> {
        let mut floor = Floor { count: points.len(), ..Floor::default() };
        floor.points.get_mut(..points.len())?.copy_from_slice(points);
        floor.points[..points.len()].sort_by(|a, b| a.0.total_cmp(&b.0));
        Some(floor)
    }

    /// The lowest tilt at `azimuth`, never under `lowest`.
    pub fn at(&self, azimuth: f64, lowest: f64) -> f64 {
        let points = &self.points[..self.count];
        let (Some(first), Some(last)) = (points.first(), points.last()) else {
            return lowest;
        };
        let low = match points.iter().position(|p| p.0 >= azimuth) {
            Some(0) => first.1,
            None => last.1,
            Some(k) => {
                let (a, b) = (points[k - 1], points[k]);
                a.1 + (b.1 - a.1) * (azimuth - a.0) / (b.0 - a.0)
            }
        };
        low.max(lowest)
    }
}

/// One mount's arc, in its own frame (azimuth from the arc's middle, elevation from the plane square to the turning axis).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Arc {
    /// How far it turns to each side of the arc's middle, and how high it tilts, rad. The lowest is the mount's `min_elevation`,
    /// and `floor` where its own hull lets it dip less.
    pub half: f64,
    pub max_elevation: f64,
    pub floor: Floor,
    /// The azimuth it rests at, and how high its barrels lie there (level as made).
    pub rest: f64,
    pub rest_tilt: f64,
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
    /// The gun in the same housing (an index in the same rows), and whether the housing is this one's (`housemates`); and whether this one
    /// waits for that housing to come round to its line.
    pub mate: Option<(usize, bool)>,
    pub waits: bool,
    /// A launcher's: how far off its tubes a target may lie for a round to leave, rad; 0 for a gun, whose barrels point at it.
    pub launch: f64,
}

impl Arc {
    /// An arc turning `half` each side of its middle, tilting up to `max_elevation` and resting at `rest`, with no neighbor.
    pub fn new(half: f64, max_elevation: f64, rest: f64) -> Arc {
        let half = half.clamp(0.0, PI);
        Arc {
            half,
            max_elevation: max_elevation.clamp(-FRAC_PI_2, FRAC_PI_2),
            floor: Floor::default(),
            rest: wrap(rest).clamp(-half, half),
            rest_tilt: 0.0,
            neighbor: None,
            toward: 0.0,
            keep_off: 0.0,
            near: 0.0,
            near_tilt: 0.0,
            least: 0.0,
            want: None,
            idle_s: 0.0,
            mate: None,
            waits: false,
            launch: 0.0,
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
            && elevation >= self.floor.at(wrap(azimuth), min_elevation) - EDGE_RAD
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
        let low = self.floor.at(azimuth, min_elevation);
        let elevation = want_elevation.clamp(low, self.max_elevation.max(low));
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
    /// neighbor's way it is always raised: it waits there until it is, and lowers no further until it has turned out. Where its
    /// hull lets it dip less it rises first, and turns no further until it is high enough.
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
        let low = self.floor.at(az, min_elevation);
        if el < low - EDGE_RAD {
            let risen = elevation + elevation_step;
            (az, el) = if risen >= low { (az, low) } else { (azimuth, risen.max(self.floor.at(azimuth, min_elevation))) };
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

impl Mount {
    /// Whether it is a gun on a hinge: it tilts by itself, and its ship's helm turns it round. It fires as a fixed gun does, once
    /// its barrels' line meets the target.
    pub fn hinged(&self) -> bool {
        self.fixed && self.arc.is_some()
    }

    /// The ship-frame way its helm brings onto a target: a hinged gun's level line, a fixed gun's axis (for a turret, its base's up).
    pub fn helm_line(&self) -> Vector3 {
        if self.hinged() { self.zero } else { self.axis }
    }

    /// Lays a hinged gun on its pilot's trigger for one tick: on the target at `at` moving at `velocity`, or level with none. The way
    /// its barrels point (World).
    pub fn lay_hinge(&mut self, f: &Frame, ship_velocity: Vector3, target: Option<(Vector3, Vector3)>, dt: f64) -> Vector3 {
        let Some(arc) = self.arc else {
            return f.up;
        };
        let gun = self.spec.gun();
        (self.azimuth, self.elevation) = match target {
            Some((at, velocity)) => {
                let a = aim(&arc, self, f, ship_velocity, &gun, at, velocity, dt);
                (a.azimuth, a.elevation)
            }
            None => arc.lay(self.azimuth, self.elevation, 0.0, 0.0, self.min_elevation, gun.traverse_rad_s * dt, gun.elevation_rad_s * dt),
        };
        direction_of(f, self.azimuth, self.elevation)
    }
}

impl Mount {
    /// The mount's frame on its ship's `basis`, its pivot at `pivot` (World).
    pub fn frame_at(&self, basis: &Basis, pivot: Vector3) -> Frame {
        Frame { pivot, ..frame(basis, Vector3::ZERO, Vector3::ZERO, self.axis, self.zero) }
    }

    /// The way a launcher's tubes look now (World, unit): its cells' own axis, or for one that turns where it points.
    pub fn cell_way(&self, basis: &Basis) -> Vector3 {
        match self.arc {
            Some(_) => direction_of(&self.frame_at(basis, Vector3::ZERO), self.azimuth, self.elevation),
            None => normalized(xform(basis, self.axis)),
        }
    }

    /// Turns a launcher on an arc for `dt` seconds toward `toward` (World, unit). Whether a round may leave: its tubes look that way as
    /// near as they can. A launcher without an arc always may.
    pub fn turn_tubes(&mut self, basis: &Basis, toward: Vector3, dt: f64) -> bool {
        let Some(arc) = self.arc else {
            return true;
        };
        let (azimuth, elevation) = angles_of(&self.frame_at(basis, Vector3::ZERO), toward);
        let (turn, lift) = (self.spec.traverse_rad_s * dt, self.spec.elevation_rad_s * dt);
        (self.azimuth, self.elevation) = arc.lay(self.azimuth, self.elevation, azimuth, elevation, self.min_elevation, turn, lift);
        between((self.azimuth, self.elevation), arc.nearest(azimuth, elevation, self.min_elevation)) <= LAID_RAD
    }
}

/// One tick of a mount on an arc that is not aiming as a gun does: a battery turns to where it wants its barrels, and one with
/// nothing to aim at goes back to its rest after a while.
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
        (m.azimuth, m.elevation) = arc.lay(m.azimuth, m.elevation, arc.rest, arc.rest_tilt, m.min_elevation, turn, raise);
    }
    m.arc = Some(arc);
}

/// The neighbors' and housemates' indices once the mounts at `gone` (ascending) have left the rows, the rest keeping their order.
pub fn renumber(mounts: &mut [Mount], gone: &[usize]) {
    if gone.is_empty() {
        return;
    }
    for arc in mounts.iter_mut().filter_map(|m| m.arc.as_mut()) {
        let now = |k: usize| (!gone.contains(&k)).then(|| k - gone.iter().filter(|&&g| g < k).count());
        arc.neighbor = arc.neighbor.and_then(now);
        arc.mate = arc.mate.and_then(|(k, leads)| Some((now(k)?, leads)));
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
