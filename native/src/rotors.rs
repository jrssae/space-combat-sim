// The pieces that turn on capital ships (docs/architecture/capital-ships/framework-hulls-damage.md): a rotating section goes
// round its axis at its spin, a part with two poses swings between them, a turning gun stands where its mount aims. One row a
// piece holds its turn wherever the ship is: near, the capitals' flight turns it on once a tick (`step`) and the engine's body
// takes the pose; in the low-attention tier the tier does (`turn_on`), and what is drawn, what a far shot meets and what a
// returning body takes all read the same turn. Engine-free and worked in order on the caller's thread; the shell is
// `rotor_rows.rs`. Its maths is the engine's own, step by step in single precision, so a piece stands to the last bit where
// `Transform3D` and `Basis(axis, angle)` would put it.
use std::collections::HashMap;
use std::f64::consts::TAU;

use godot::builtin::{Basis, Vector3};

use crate::row_commands::IdMap;
use crate::rows::FarPart;
use crate::v3::{add, col_a, col_b, col_c, cross, distance, dot, length, length_squared, normalized, scale, sub, xform};

/// A place in the frame it is given in: the axes and the origin.
pub type Pose = (Basis, Vector3);

/// Beyond the player's near radius by this much before a piece's body leaves Jolt, m, so a ship on the edge does not flip it
/// every tick.
pub const PARK_MARGIN_M: f64 = 200.0;

/// How a turning gun's body hangs on its ship (`CapitalGunPair`): its base, the axis it turns round and the way of azimuth 0, the
/// pin it tilts on, what turns its axes to the ship's while it rests, and whether it only turns (a housing).
#[derive(Clone, Copy, Debug)]
pub struct Stand {
    pub at: Vector3,
    pub up: Vector3,
    pub zero: Vector3,
    pub trunnion: Vector3,
    pub unrest: Basis,
    pub turns_only: bool,
}

/// The two poses of a part that opens and closes (`CapitalPosedPart`): the turns it has open and closed (rad, either way round; as
/// built it stands at 0), moving at `speed` (rad/s) to the one it was last told. A part that `slides` goes along its axis in place
/// of round it, its turns in meters. Closed it is drawn `width` as wide along its axis as open, drawn in evenly on the way (1: as it is).
#[derive(Clone, Copy, Debug)]
pub struct Swing {
    pub open: f64,
    pub closed: f64,
    pub speed: f64,
    pub shut: bool,
    pub slides: bool,
    pub width: f64,
}

/// One turning piece of a ship.
#[derive(Clone, Debug)]
pub struct Rotor {
    /// Its body and that body's `Damageable`.
    pub body: i64,
    pub hull: i64,
    /// Its pivot on the hull, the unit axis it turns round, its spin (rad/s) and how far its skin reaches from the pivot, m.
    pub pivot: Vector3,
    pub axis: Vector3,
    pub spin: f64,
    pub reach_m: f64,
    /// Its turn now, radians: from 0 to a full turn, or between its two poses (meters for one that slides).
    pub turn: f64,
    /// Whether its body moves in Jolt: near the player.
    pub near: bool,
    /// Its ship is shrunk in a jump vortex, its body out of play: it turns on, and nothing else of it changes.
    pub folded: bool,
    /// A gun's stand and where it aims, azimuth and elevation; none for a rotating section.
    pub stand: Option<(Stand, [f64; 2])>,
    /// Where on the gun it stands on it goes round by itself, about its `axis` at its spin (`CapitalGunCrest`), in that gun's frame; none:
    /// it moves with the gun.
    pub axle: Option<Vector3>,
    /// The poses of a part that opens and closes; none for one that spins.
    pub swing: Option<Swing>,
}

impl Rotor {
    /// Turned on by `dt` seconds: at its spin, or toward the pose it was told, where it stops exactly.
    pub fn turn_on(&mut self, dt: f64) {
        self.turn = match self.swing {
            Some(swing) => {
                let to = if swing.shut { swing.closed } else { swing.open };
                let (left, step) = (to - self.turn, swing.speed * dt);
                if left.abs() <= step { to } else { self.turn + step.copysign(left) }
            }
            None => (self.turn + self.spin * dt).rem_euclid(TAU),
        };
    }

    /// Where it stands on a hull at `hull`, turned as it is now.
    pub fn pose(&self, hull: &Pose) -> Pose {
        match &self.stand {
            Some((stand, aim)) => {
                let gun = compose(hull, &stand.held(*aim));
                self.axle.map_or(gun, |at| compose(&gun, &(turned(self.axis, self.turn), at)))
            }
            None if self.swing.is_some_and(|swing| swing.slides) => {
                compose(hull, &(Basis::IDENTITY, add(self.pivot, scale(self.axis, self.turn as f32))))
            }
            None => compose(hull, &(turned(self.axis, self.turn), self.pivot)),
        }
    }

    /// Where its picture stands on a hull at `hull`: its place, with a part that draws in as wide as it is by now.
    pub fn drawn(&self, hull: &Pose) -> Pose {
        let pose = self.pose(hull);
        match self.swing {
            Some(swing) if swing.width != 1.0 => {
                let share = (self.turn - swing.open) / (swing.closed - swing.open);
                compose(&pose, &(squeezed(self.axis, 1.0 + (swing.width - 1.0) * share), Vector3::ZERO))
            }
            _ => pose,
        }
    }

    // Whether the player flies near enough to its skin for its body to move in Jolt; no live player keeps it moving.
    fn is_near(&self, hull: &Pose, player: Option<Vector3>, near_m: f64) -> bool {
        let Some(player) = player else {
            return true;
        };
        let gap = f64::from(distance(player, place(hull, self.pivot))) - self.reach_m;
        gap <= near_m + if self.near { PARK_MARGIN_M } else { 0.0 }
    }
}

impl Stand {
    /// Where the gun's body stands on the ship aimed at `aim`: on the pin with both its angles, a housing on the base with one.
    pub fn held(&self, aim: [f64; 2]) -> Pose {
        let ahead = add(
            scale(self.zero, libm::cos(aim[0]) as f32),
            scale(cross(self.up, self.zero), libm::sin(aim[0]) as f32),
        );
        // `Basis.looking_at`: -z along `ahead`, y nearest the axis.
        let z = scale(normalized(ahead), -1.0);
        let x = normalized(cross(self.up, z));
        let yaw = columns(x, cross(z, x), z);
        if self.turns_only {
            return compose(&(yaw, self.at), &(self.unrest, Vector3::ZERO));
        }
        let pitch = turned(Vector3::new(1.0, 0.0, 0.0), aim[1]);
        let (tilted, _) = compose(&(yaw, Vector3::ZERO), &(pitch, Vector3::ZERO));
        compose(&(tilted, add(self.at, xform(&yaw, self.trunnion))), &(self.unrest, Vector3::ZERO))
    }
}

/// How a ship's hull moves this tick: its pose, its velocity and its spin (World frame).
#[derive(Clone, Copy, Debug)]
pub struct Motion {
    pub pose: Pose,
    pub velocity: Vector3,
    pub angular: Vector3,
}

impl Motion {
    // Its pose `dt` seconds on, where Jolt's step will take it.
    fn ahead(&self, dt: f64) -> Pose {
        let mut basis = self.pose.0;
        if length_squared(self.angular) > 1e-12 {
            let round = turned(normalized(self.angular), f64::from(length(self.angular)) * dt);
            basis = compose(&(round, Vector3::ZERO), &(basis, Vector3::ZERO)).0;
        }
        (orthonormal(&basis), add(self.pose.1, scale(self.velocity, dt as f32)))
    }
}

/// What the engine's body of one piece takes this tick: its turn, whether it moves in Jolt, and where Jolt's step carries it.
#[derive(Clone, Copy, Debug)]
pub struct Placed {
    pub turn: f64,
    pub near: bool,
    pub pose: Pose,
}

/// Every ship's turning pieces by its body's id, in the order the ship lists them.
#[derive(Default)]
pub struct Rotors {
    by_ship: IdMap<Vec<Rotor>>,
}

impl Rotors {
    pub fn set(&mut self, ship: i64, rotors: Vec<Rotor>) {
        self.by_ship.insert(ship, rotors);
    }

    pub fn remove(&mut self, ship: i64) {
        self.by_ship.remove(&ship);
    }

    /// Ship `ship`'s pieces; none for a ship without.
    pub fn of(&self, ship: i64) -> &[Rotor] {
        HashMap::get(&self.by_ship, &ship).map_or(&[], Vec::as_slice)
    }

    pub fn of_mut(&mut self, ship: i64) -> &mut [Rotor] {
        self.by_ship.get_mut(&ship).map_or(&mut [], Vec::as_mut_slice)
    }

    /// One tick of the pieces of `ship` in play, its hull moving as `hull`, each placed where the hull will be after this tick's
    /// step so the two go together. `aims` gives its turning guns' angles in their order, `player` a live player's place and
    /// `near_m` the radius their bodies move in. Appends one entry a piece.
    #[allow(clippy::too_many_arguments)]
    pub fn step(
        &mut self,
        ship: i64,
        hull: &Motion,
        aims: &mut impl Iterator<Item = [f64; 2]>,
        player: Option<Vector3>,
        near_m: f64,
        dt: f64,
        out: &mut Vec<Placed>,
    ) {
        let ahead = hull.ahead(dt);
        for r in self.of_mut(ship) {
            r.turn_on(dt);
            if let Some((_, aim)) = &mut r.stand
                && let Some(next) = aims.next()
            {
                *aim = next;
            }
            if !r.folded {
                r.near = r.is_near(&hull.pose, player, near_m);
            }
            out.push(Placed { turn: r.turn, near: r.near, pose: r.pose(&ahead) });
        }
    }

    /// The parts of ship `ship` that open and close go to their closed pose, or to their open one.
    pub fn close(&mut self, ship: i64, shut: bool) {
        self.of_mut(ship).iter_mut().filter_map(|r| r.swing.as_mut()).for_each(|swing| swing.shut = shut);
    }

    /// Piece `index` of ship `ship` spins at `spin` rad/s from now on, from the turn it has.
    pub fn spin(&mut self, ship: i64, index: usize, spin: f64) {
        if let Some(r) = self.of_mut(ship).get_mut(index) {
            r.spin = spin;
        }
    }

    /// Ship `ship`, a tier row, turned on by `dt` seconds.
    pub fn turn_on(&mut self, ship: i64, dt: f64) {
        self.of_mut(ship).iter_mut().for_each(|r| r.turn_on(dt));
    }

    /// Appends the rotating sections of ship `ship`, a tier row at `hull` flying at `velocity`: what a shot can meet beside its hull.
    /// Its turning guns are left out: their aim out there is not kept up.
    pub fn far_parts(&self, ship: i64, hull: &Pose, velocity: Vector3, out: &mut Vec<FarPart>) {
        out.extend(self.of(ship).iter().filter(|r| r.stand.is_none() && !r.folded).map(|r| {
            let (basis, origin) = r.pose(hull);
            FarPart { body: r.body, hull: r.hull, basis, origin, velocity }
        }));
    }
}

/// Point `at` of the frame `pose`, in the frame `pose` is given in.
pub fn place(pose: &Pose, at: Vector3) -> Vector3 {
    add(pose.1, xform(&pose.0, at))
}

/// `b`, given in the frame `a`, in the frame `a` is given in.
pub fn compose(a: &Pose, b: &Pose) -> Pose {
    let r = &b.0.rows;
    let row = |k: usize| {
        let f = a.0.rows[k];
        add(add(scale(r[0], f.x), scale(r[1], f.y)), scale(r[2], f.z))
    };
    (Basis { rows: [row(0), row(1), row(2)] }, place(a, b.1))
}

/// `Basis(axis, angle)`: the rotation by `angle`, rad, round the unit vector `axis`.
pub fn turned(axis: Vector3, angle: f64) -> Basis {
    let at = f64::from(angle as f32);
    let (s, c) = (libm::sin(at) as f32, libm::cos(at) as f32);
    let t = 1.0 - c;
    let (x, y, z) = (axis.x, axis.y, axis.z);
    let (xy, xz, yz) = (x * y * t, x * z * t, y * z * t);
    let on = |a: f32| a * a + c * (1.0 - a * a);
    Basis {
        rows: [
            Vector3::new(on(x), xy - z * s, xz + y * s),
            Vector3::new(xy + z * s, on(y), yz - x * s),
            Vector3::new(xz - y * s, yz + x * s, on(z)),
        ],
    }
}

/// What makes a thing `width` as wide along the unit vector `axis` and leaves it as it was across.
fn squeezed(axis: Vector3, width: f64) -> Basis {
    let by = scale(axis, (width - 1.0) as f32);
    columns(
        add(Vector3::new(1.0, 0.0, 0.0), scale(by, axis.x)),
        add(Vector3::new(0.0, 1.0, 0.0), scale(by, axis.y)),
        add(Vector3::new(0.0, 0.0, 1.0), scale(by, axis.z)),
    )
}

// `Basis.orthonormalized()`.
fn orthonormal(b: &Basis) -> Basis {
    let x = normalized(col_a(b));
    let y = col_b(b);
    let y = normalized(sub(y, scale(x, dot(x, y))));
    let z = col_c(b);
    let z = normalized(sub(sub(z, scale(x, dot(x, z))), scale(y, dot(y, z))));
    columns(x, y, z)
}

fn columns(x: Vector3, y: Vector3, z: Vector3) -> Basis {
    Basis { rows: [Vector3::new(x.x, y.x, z.x), Vector3::new(x.y, y.y, z.y), Vector3::new(x.z, y.z, z.z)] }
}

#[cfg(test)]
mod tests;
