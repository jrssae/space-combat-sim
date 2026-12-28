//! Who flies through the wall of a standing jump vortex: each ship's way since the last tick, in the vortex's own frame (origin the
//! mouth's middle, +z down the funnel), against the wall as it is drawn now, so neither a fast ship skips it nor a wall that moves
//! over a ship counts as crossed. The wall is the surface `z = wall_m(share)` over the mouth's ellipse as far as the funnel is
//! unfolded; the mouth's plane is open, the base is not. A long hull is followed at its bow, middle and stern.
//! Engine-free (test_sim_core reads this file).
use std::collections::HashMap;

use godot::builtin::{Basis, Vector3};

use crate::rows::{FLAG_HULL_ACTIVE, FLAG_SHELTERED, FLAG_TIER, Rows};
use crate::v3::{add, affine_inverse_xform, col_c, dist_sq, length, scale, sub};

/// A way longer than this many times what the ship flies in the tick, and `JUMP_M` more, is no flight: it was put there.
const JUMP_TIMES: f64 = 4.0;
const JUMP_M: f64 = 20.0;
/// The way is looked at every `STEP_M`, at most `MOST_STEPS` times.
const STEP_M: f64 = 8.0;
const MOST_STEPS: usize = 64;

/// One vortex now: its id, its frame (`basis` orthonormal), the half axes of its mouth, how far it is unfolded (a share of them), how fast
/// its place itself moves, and how deep its wall lies at even steps from the axis to that rim, m.
#[derive(Clone, Debug)]
pub struct Wall {
    pub id: i64,
    pub basis: Basis,
    pub origin: Vector3,
    pub half: [f64; 2],
    pub shown: f64,
    pub velocity: Vector3,
    pub depths: Vec<f64>,
}

impl Wall {
    fn depth_m(&self) -> f64 {
        self.depths.iter().copied().fold(0.0, f64::max)
    }

    // The share of the mouth's half axes at which `at` lies off the axis.
    fn share(&self, at: Vector3) -> f64 {
        let x = f64::from(at.x) / self.half[0];
        let y = f64::from(at.y) / self.half[1];
        (x * x + y * y).sqrt()
    }

    // How far behind the wall `at` is (negative: in the funnel or before it), m, `s` its share off the axis within the unfolded rim.
    fn behind_m(&self, at: Vector3, s: f64) -> f64 {
        let last = self.depths.len() - 1;
        let k = s / self.shown * last as f64;
        let i = (k as usize).min(last - 1);
        let part = k - i as f64;
        f64::from(at.z) - (self.depths[i] * (1.0 - part) + self.depths[i + 1] * part)
    }

    /// Whether the way from `from` to `to` (the vortex's frame) goes through the wall.
    pub fn is_crossed(&self, from: Vector3, to: Vector3) -> bool {
        let way = sub(to, from);
        let far = f64::from(length(way));
        let steps = ((far / STEP_M).ceil() as usize).clamp(1, MOST_STEPS);
        let mut before: Option<bool> = None;
        for k in 0..=steps {
            let at = if k == steps { to } else { add(from, scale(way, (k as f64 / steps as f64) as f32)) };
            let s = self.share(at);
            // Past the unfolded rim there is no wall: a ship may fly round it.
            let side = (s < self.shown).then(|| self.behind_m(at, s) > 0.0);
            if let (Some(a), Some(b)) = (before, side)
                && a != b
            {
                return true;
            }
            before = side;
        }
        false
    }
}

/// Where each ship was in each vortex's frame at the last step, and the long hulls.
#[derive(Default)]
pub struct Walls {
    last: HashMap<(i64, i64), [Vector3; 3]>,
    /// From the middle to the bow of each long hull, m, by body.
    pub reach: HashMap<i64, f64>,
}

impl Walls {
    /// One tick of `delta` s: the ships that went through a wall, as (index of the vortex in `walls`, body). Rows with no body of their
    /// own in play (the low-attention tier's, those in a station's bay) are left out.
    pub fn step(&mut self, walls: &[Wall], rows: &Rows, hull_rows: &[u32], delta: f64) -> Vec<(usize, i64)> {
        let mut out = Vec::new();
        let mut now: HashMap<(i64, i64), [Vector3; 3]> = HashMap::new();
        for (w, wall) in walls.iter().enumerate() {
            let depth = wall.depth_m();
            if wall.depths.len() < 2 || wall.shown <= 0.0 || depth <= 0.0 || wall.half[0] <= 0.0 || wall.half[1] <= 0.0 {
                continue;
            }
            let middle = add(wall.origin, scale(col_c(&wall.basis), (0.5 * depth) as f32));
            let round = wall.half[0].max(wall.half[1]) + 0.5 * depth;
            for &row in hull_rows {
                let j = row as usize;
                let flags = rows.flags[j];
                if !rows.rigid[j] || flags & FLAG_HULL_ACTIVE == 0 || flags & (FLAG_TIER | FLAG_SHELTERED) != 0 {
                    continue;
                }
                let at = rows.positions[j];
                let step_m = f64::from(length(sub(rows.velocities[j], wall.velocity))) * delta;
                let near = round + rows.radii[j] + 2.0 * step_m + JUMP_M;
                if f64::from(dist_sq(at, middle)) > near * near {
                    continue;
                }
                let body = rows.body_ids[j];
                let id = &body;
                let long = scale(col_c(&rows.bases[j]), self.reach.get(id).copied().unwrap_or(0.0) as f32);
                let places = [at, sub(at, long), add(at, long)].map(|p| affine_inverse_xform(&wall.basis, wall.origin, p));
                let key = &(wall.id, body);
                if let Some(before) = self.last.get(key) {
                    // Its ends too: a hull just listed as long, or put down turned, did not sweep there.
                    let most = JUMP_TIMES * step_m + JUMP_M;
                    let flew = |k: usize| f64::from(length(sub(places[k], before[k]))) <= most;
                    if flew(0) && (0..3).any(|k| flew(k) && wall.is_crossed(before[k], places[k])) {
                        out.push((w, body));
                    }
                }
                now.insert(*key, places);
            }
        }
        self.last = now;
        out
    }
}

#[cfg(test)]
mod tests;
