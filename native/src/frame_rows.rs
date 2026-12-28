// The free-falling frame's shell on the core (M6-T04, D64): GDScript sets the star system and the anchor, the World takes the
// tick's sample first in the tick and steps the anchor last, and the flight step reads the residual per ship. Converts
// between the game's axes (y up) and the kernel's (z north): kernel (x, y, z) = game (x, -z, y), both right-handed.
use godot::prelude::*;

use crate::ephemeris::V3;
use crate::ephemeris_binding::ScsEphemeris;
use crate::frame::{Anchor, Frame};
use crate::kernels::flight::Rest;
use crate::sim_core::ScsSimCore;

fn to_kernel(x: f64, y: f64, z: f64) -> V3 {
    [x, -z, y]
}

/// A frame vector in the game's axes.
pub(crate) fn to_game(v: V3) -> [f64; 3] {
    [v[0] + 0.0, v[2] + 0.0, 0.0 - v[1]] // never a negative zero: a frame at rest reads as plain zeros
}

// `BodyKind.CAPITAL`.
const KIND_CAPITAL: u8 = 1;

fn game_vector(v: V3) -> Vector3 {
    let g = to_game(v);
    Vector3::new(g[0] as f32, g[1] as f32, g[2] as f32)
}

/// What each mover at `positions` (World coordinates) feels from `frame` this tick, into `out`, the same bits as
/// `frame_residual_at` per mover; false, with `out` empty, while the frame is quiet, so a caller adds nothing.
pub(crate) fn residuals(frame: &Frame, positions: &[Vector3], scratch: &mut Vec<V3>, out: &mut Vec<Vector3>) -> bool {
    out.clear();
    if !frame.active() || positions.is_empty() {
        return false;
    }
    scratch.clear();
    scratch.extend(positions.iter().map(|p| to_kernel(f64::from(p.x), f64::from(p.y), f64::from(p.z))));
    frame.residual_rows(scratch);
    out.extend(scratch.iter().map(|&g| game_vector(g)));
    true
}

impl ScsSimCore {
    /// What a mover at `local` (World coordinates) feels from the frame this tick, or None while the frame is quiet, so a
    /// caller adds nothing and keeps today's bits.
    pub(crate) fn frame_residual_at(&self, local: Vector3) -> Option<Vector3> {
        if !self.frame.active() {
            return None;
        }
        let at = to_kernel(f64::from(local.x), f64::from(local.y), f64::from(local.z));
        Some(game_vector(self.frame.residual(at)))
    }

    /// The local frame's velocity against its anchor, in 32 bits for the drawing; zero while it rides.
    pub(crate) fn frame_velocity(&self) -> Vector3 {
        game_vector(self.frame.origin_velocity())
    }

    /// The World's rest (M6-T08, D64): the anchor's velocity and acceleration in the local frame, what "at rest" means for
    /// every ship that reads no reference of its own. Zero while the frame rides its anchor.
    pub(crate) fn frame_rest(&self) -> Rest {
        let (v, a) = (self.frame.origin_velocity(), self.frame.origin_pull());
        if v == [0.0; 3] && a == [0.0; 3] {
            return Rest::ZERO;
        }
        Rest { velocity: game_vector([-v[0], -v[1], -v[2]]), accel: game_vector([-a[0], -a[1], -a[2]]) }
    }

    /// The velocity in the local frame of what is tied to the World's anchor (`WorldFrame.anchored_velocity`): the anchor's,
    /// or that of the rail it was laid out on while the frame falls with something else.
    pub(crate) fn anchored_velocity(&self) -> Vector3 {
        self.frame.home_velocity().map_or_else(|| self.frame_rest().velocity, game_vector)
    }

    /// The body a mover at `local` (World coordinates) has hit this tick, if any (M6-T08).
    pub(crate) fn frame_inside_body(&self, local: Vector3) -> Option<usize> {
        self.frame.inside_body(to_kernel(f64::from(local.x), f64::from(local.y), f64::from(local.z)))
    }
}

// A body's local state as `[px, py, pz, vx, vy, vz]` (game axes, 64-bit).
fn state_numbers(state: crate::ephemeris::State) -> [f64; 6] {
    let (p, v) = (to_game(state.position), to_game(state.velocity));
    [p[0], p[1], p[2], v[0], v[1], v[2]]
}

#[godot_api(secondary)]
impl ScsSimCore {
    /// The star system the frame falls in, copied from `ephemeris`, with its pull floor (m/s^2). The anchor is dropped.
    #[func]
    fn frame_set_system(&mut self, ephemeris: Gd<ScsEphemeris>, a_min: f64) {
        let system = ephemeris.bind().system().clone();
        self.frame.set_system(system, a_min);
    }

    /// No star system: nothing pulls.
    #[func]
    fn frame_clear(&mut self) {
        self.frame.clear();
    }

    /// Anchors the frame on a place or body's rail (an ephemeris index). False for an unknown index.
    #[func]
    fn frame_anchor_on_rail(&mut self, place: i64) -> bool {
        usize::try_from(place).is_ok_and(|p| self.frame.anchor_on_rail(p))
    }

    /// Anchors the frame on a free-falling particle: `state` is position then velocity (six numbers, m and m/s, game axes)
    /// against body `home`'s centre at `time_s`; `dt` is the physics tick it will be stepped with.
    #[func]
    fn frame_anchor_in_orbit(&mut self, home: i64, state: PackedFloat64Array, time_s: f64, dt: f64) -> bool {
        let (Ok(home), [px, py, pz, vx, vy, vz]) = (usize::try_from(home), state.as_slice()) else {
            return false;
        };
        let (position, velocity) = (to_kernel(*px, *py, *pz), to_kernel(*vx, *vy, *vz));
        self.frame.anchor_in_orbit(home, position, velocity, time_s, dt)
    }

    /// Where the World's local origin is against the anchor, metres (the World's `origin`, game axes).
    #[func]
    fn frame_set_origin(&mut self, x: f64, y: f64, z: f64) {
        self.frame.set_origin(to_kernel(x, y, z));
    }

    /// The local frame's velocity against a new anchor, m/s (game axes), once every mover has taken the change (M7-T66):
    /// zero rides it.
    #[func]
    fn frame_set_origin_velocity(&mut self, x: f64, y: f64, z: f64) {
        self.frame.set_origin_velocity(to_kernel(x, y, z));
    }

    /// How fast the rail the world was laid out on moves in the local frame, m/s (game axes), while the frame falls with
    /// something else: what is tied to the anchor rides it. Given each tick; dropped when the frame takes an anchor.
    #[func]
    fn frame_set_home_velocity(&mut self, x: f64, y: f64, z: f64) {
        self.frame.set_home_velocity(to_kernel(x, y, z));
    }

    /// The tick's gravity sample at sim time `time_s`; true when anything near the local space pulls.
    #[func]
    fn frame_sample(&mut self, time_s: f64) -> bool {
        self.frame.sample(time_s)
    }

    /// The frame's step, last in the tick: the anchor, and the local origin while it is off the anchor.
    #[func]
    fn frame_step(&mut self, dt: f64) {
        self.frame.step(dt);
    }

    /// A velocity rebase (D64): the frame gains `dv` (m/s, game axes) against its anchor, and every velocity the core
    /// holds loses it. The caller takes the same `dv` off every body and node.
    #[func]
    fn boost(&mut self, dv: Vector3) {
        self.frame.boost(to_kernel(f64::from(dv.x), f64::from(dv.y), f64::from(dv.z)));
        self.boost_rows(dv);
    }

    /// The velocity rebase back onto the anchor: returns the `dv` it took off every velocity the core holds, for the
    /// caller to take off every body and node. `dt` is the tick the frame is stepped with.
    #[func]
    fn boost_to_anchor(&mut self, dt: f64) -> Vector3 {
        let dv = game_vector(self.frame.boost_to_anchor(dt));
        self.boost_rows(dv);
        dv
    }

    /// Where the local origin is against the anchor, metres (three numbers, game axes, 64-bit).
    #[func]
    fn frame_origin(&self) -> PackedFloat64Array {
        PackedFloat64Array::from(&to_game(self.frame.origin())[..])
    }

    /// The local origin's velocity against the anchor, m/s (three numbers, game axes, 64-bit); zero while riding.
    #[func]
    fn frame_origin_velocity(&self) -> PackedFloat64Array {
        PackedFloat64Array::from(&to_game(self.frame.origin_velocity())[..])
    }

    /// Whether the frame rides its anchor.
    #[func]
    fn frame_riding(&self) -> bool {
        self.frame.riding()
    }

    /// Whether the last sample found anything pulling near the local space.
    #[func]
    fn frame_active(&self) -> bool {
        self.frame.active()
    }

    /// The residual at `local` (World coordinates, m/s^2); zero while the frame is quiet.
    #[func]
    fn frame_residual(&self, local: Vector3) -> Vector3 {
        self.frame_residual_at(local).unwrap_or(Vector3::ZERO)
    }

    /// Gravity's last tick on the movers (M6-T07): `[ships, tier rows, bolts, tier us, bolts us]`, the movers that took the
    /// frame's pull and the wall-clock cost of the tier's and the bolts' batches (the ships' share is inside the flight step).
    #[func]
    fn gravity_readouts(&self) -> PackedInt64Array {
        PackedInt64Array::from(
            &[self.ships_pulled, self.tier_pulled, self.bolts_pulled, self.tier_pull_us, self.bolt_pull_us][..],
        )
    }

    /// The World's rest (M6-T08): `[velocity, accel]`, the anchor's velocity (m/s) and acceleration (m/s^2) in the local
    /// frame; zeros while the frame rides its anchor.
    #[func]
    fn frame_rest_state(&self) -> PackedVector3Array {
        let rest = self.frame_rest();
        PackedVector3Array::from(&[rest.velocity, rest.accel][..])
    }

    /// The body that pulls hardest at `local` (World coordinates) and what the HUD's reference needs of it (M6-T08):
    /// `[index, px, py, pz, vx, vy, vz, pull_x, pull_y, pull_z]`, its centre and velocity in the local frame and its pull at
    /// `local` under the zone rule (game axes, 64-bit). Empty where nothing pulls. `dt` is the tick the frame is stepped with.
    #[func]
    fn frame_reference_body(&self, local: Vector3, dt: f64) -> PackedFloat64Array {
        let at = to_kernel(f64::from(local.x), f64::from(local.y), f64::from(local.z));
        let Some((index, pull)) = self.frame.dominant_at(at) else {
            return PackedFloat64Array::new();
        };
        let Some(state) = self.frame.body_local_state(index, dt) else {
            return PackedFloat64Array::new();
        };
        let (s, g) = (state_numbers(state), to_game(pull));
        PackedFloat64Array::from(&[index as f64, s[0], s[1], s[2], s[3], s[4], s[5], g[0], g[1], g[2]][..])
    }

    /// Body or place `index`'s centre and velocity in the local frame, `[px, py, pz, vx, vy, vz]` (game axes, 64-bit);
    /// empty with no anchor or an unknown index.
    #[func]
    fn frame_body_state(&self, index: i64, dt: f64) -> PackedFloat64Array {
        usize::try_from(index)
            .ok()
            .and_then(|i| self.frame.body_local_state(i, dt))
            .map_or_else(PackedFloat64Array::new, |s| PackedFloat64Array::from(&state_numbers(s)[..]))
    }

    /// How close to each body's centre a mover is destroyed (its radius plus its atmosphere's top), by ephemeris index; 0
    /// for a place or a body nothing hits. Set again after every `frame_set_system`.
    #[func]
    fn frame_set_impact_radii(&mut self, radii: PackedFloat64Array) {
        self.frame.set_impact_radii(radii.as_slice().to_vec());
    }

    /// The ships and capitals among the rows (tier rows included) that hit a body this tick (M6-T08, D67): `[body id, body
    /// index, ...]`. Empty while the frame is quiet.
    #[func]
    fn frame_impacts(&self) -> PackedInt64Array {
        let mut out = PackedInt64Array::new();
        if !self.frame.active() {
            return out;
        }
        let r = &self.rows;
        for j in 0..r.positions.len() {
            if r.is_static[j] || !(r.kinds[j] == crate::sim_core::KIND_SHIP || r.kinds[j] == KIND_CAPITAL) {
                continue;
            }
            if let Some(index) = self.frame_inside_body(r.positions[j]) {
                out.push(r.body_ids[j]);
                out.push(index as i64);
            }
        }
        out
    }

    /// What the frame falls with: `none`, `rail` (a place's orbit) or `orbit` (a free-falling particle).
    #[func]
    fn frame_anchor_kind(&self) -> GString {
        GString::from(match self.frame.anchor() {
            Anchor::None => "none",
            Anchor::Rail { .. } => "rail",
            Anchor::Particle { .. } => "orbit",
        })
    }

    /// The anchor's own pull at the last sample, m/s^2 (game axes).
    #[func]
    fn frame_pull(&self) -> Vector3 {
        game_vector(self.frame.pull())
    }

    /// The anchor against the centre of the body it orbits: that body's ephemeris index, then position and velocity (seven
    /// numbers, m and m/s, game axes, 64-bit); empty with no anchor. `dt` is the tick the frame is stepped with.
    #[func]
    fn frame_anchor_state(&self, dt: f64) -> PackedFloat64Array {
        let Some((home, state)) = self.frame.anchor_state(dt) else {
            return PackedFloat64Array::new();
        };
        let (p, v) = (to_game(state.position), to_game(state.velocity));
        PackedFloat64Array::from(&[home as f64, p[0], p[1], p[2], v[0], v[1], v[2]][..])
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_axes_map_both_ways_and_keep_up_as_north() {
        assert_eq!(to_kernel(0.0, 1.0, 0.0), [0.0, 0.0, 1.0], "the game's up is the kernel's north");
        assert_eq!(to_kernel(0.0, 0.0, -1.0), [0.0, 1.0, 0.0], "the game's forward is the kernel's y");
        let g = [3.0, -4.0, 5.0];
        let back = to_game(to_kernel(g[0], g[1], g[2]));
        assert_eq!(back, g);
    }
}
