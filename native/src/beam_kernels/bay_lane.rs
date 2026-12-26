// The way in and out of a ship's own docking bay, which its beams must never cross while a craft flies there: while it is shut to them
// (`Lane::shut`) a beam whose line would pass through it holds its shot, whoever ordered it, or goes off and keeps its charge. The ship
// sends nobody in or out while a beam still burns through it (`Lane::quiet_s`). Engine-free, as `beam_kernels`.
use godot::builtin::Vector3;

use super::{Beam, BeamDraw, Owner, CHARGING};
use crate::v3::{add, dot, scale, sub};

/// A straight lane of `radius_m` round the line `from` to `to`, in the ship's frame.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Lane {
    pub from: Vector3,
    pub to: Vector3,
    pub radius_m: f64,
    /// Somebody flies in it or is about to.
    pub shut: bool,
    /// How long no beam has crossed it, s.
    pub quiet_s: f64,
}

impl Lane {
    /// An open lane no beam has crossed yet.
    pub fn new(from: Vector3, to: Vector3, radius_m: f64) -> Lane {
        Lane { from, to, radius_m, shut: false, quiet_s: f64::INFINITY }
    }

    /// Whether the line from `at` along unit `way` for `range_m` (the ship's frame) passes through it.
    pub fn is_crossed(&self, at: Vector3, way: Vector3, range_m: f64) -> bool {
        between_sq(at, add(at, scale(way, range_m as f32)), self.from, self.to) < self.radius_m * self.radius_m
    }
}

/// Whether a beam of `owner` pointing along `way` (unit, the ship's frame) must hold for its ship's own traffic.
pub(super) fn is_shut(b: &Beam, owner: &Owner, way: Vector3) -> bool {
    owner.lane.is_some_and(|lane| lane.shut && lane.is_crossed(b.local_at, way, b.spec.range_m))
}

/// After a step: how long each lane has been free of its ship's beams, from the lines that burned this tick.
pub(super) fn listen(beams: &[Beam], owners: &mut [Owner], owner_of: &[u32], draws: &[BeamDraw], dt: f64) {
    for lane in owners.iter_mut().filter_map(|o| o.lane.as_mut()) {
        lane.quiet_s += dt;
    }
    for d in draws.iter().filter(|d| d.phase != CHARGING) {
        let b = &beams[d.beam as usize];
        if let Some(lane) = owners[owner_of[d.beam as usize] as usize].lane.as_mut()
            && lane.is_crossed(b.local_at, b.aim, b.spec.range_m)
        {
            lane.quiet_s = 0.0;
        }
    }
}

// The least distance between two stretches of line, squared.
fn between_sq(a0: Vector3, a1: Vector3, b0: Vector3, b1: Vector3) -> f64 {
    let (u, v, w) = (sub(a1, a0), sub(b1, b0), sub(a0, b0));
    let dots = |p: Vector3, q: Vector3| f64::from(dot(p, q));
    let (uu, uv, vv, uw, vw) = (dots(u, u).max(1e-12), dots(u, v), dots(v, v).max(1e-12), dots(u, w), dots(v, w));
    let skew = uu * vv - uv * uv;
    // The nearest point on the first line, held to its stretch; then the second's nearest to it, held too, and the first's to that.
    let s = if skew > 1e-9 * uu * vv { ((uv * vw - vv * uw) / skew).clamp(0.0, 1.0) } else { 0.0 };
    let t = ((uv * s + vw) / vv).clamp(0.0, 1.0);
    let s = ((uv * t - uw) / uu).clamp(0.0, 1.0);
    let gap = sub(add(w, scale(u, s as f32)), scale(v, t as f32));
    dots(gap, gap)
}
