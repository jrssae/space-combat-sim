//! Jump points as a captain sees them: from the moment one is announced until it folds, its funnel is as solid as a station, for its wall
//! kills whoever flies through it and its close whoever is still in it. `stations` leads a ship round it, or stops it short of it.
//!
//! - **The funnel** is wide at the mouth and narrow behind it: three rounds about its axis, a little wider than its wall.
//! - **Whom it leaves alone:** its opener and the ships it carries, on their way in or out (`KeepOut::exempt`).
//!
//! Engine-free (the guard in test_sim_core reads this file): plain rows and numbers in, plain numbers out. No randomness.
use std::sync::Arc;

use godot::builtin::{Basis, Vector3};

use crate::keep_out::KeepOut;
use crate::rows::{Rows, Surfaces};
use crate::surface::{VOLUME_LEN, from_packed};
use crate::v3::{RIGHT, UP, cross, dot, length, normalized, scale};

/// The rounds: from and to where along the funnel, as shares of its depth, and how wide, as a share of its mouth.
const ROUNDS: [[f64; 3]; 3] = [[0.0, 0.15, 1.0], [0.15, 0.45, 0.72], [0.45, 1.0, 0.48]];

/// The points that stand or form, a row each in the rows' frame, and whom each leaves alone.
#[derive(Clone, Default)]
pub struct Points {
    rows: Rows,
    exempt: Vec<Vec<i64>>,
}

impl Points {
    /// `outs` as they lie in the rows' frame, whose origin is at `origin`.
    pub fn place(outs: &[KeepOut], origin: [f64; 3]) -> Points {
        let mut out = Points::default();
        let mut surfaces = Surfaces::new();
        for k in outs {
            let local = |p: [f64; 3]| Vector3::new((p[0] - origin[0]) as f32, (p[1] - origin[1]) as f32, (p[2] - origin[2]) as f32);
            let (mouth, base) = (local(k.a), local(k.b));
            let way = base - mouth;
            let depth_m = f64::from(length(way));
            if depth_m < 1.0 {
                continue;
            }
            let z = scale(way, (1.0 / depth_m) as f32);
            let x = normalized(cross(if dot(z, UP).abs() < 0.9 { UP } else { RIGHT }, z));
            let id = out.exempt.len() as i64 + 1;
            // It turns, so that it counts as the round it sweeps.
            let made = from_packed(&rounds(k.mouth, depth_m), 1.0);
            out.rows.add_still(id, Basis::from_cols(x, cross(z, x), z), mouth, made.reach);
            surfaces.insert(id, Arc::new(made));
            out.exempt.push(k.exempt.clone());
        }
        out.rows.surfaces = Some(Arc::new(surfaces));
        out
    }

    /// The rows of the points that body `body` has to keep out of.
    pub fn of(&self, body: i64) -> impl Iterator<Item = (&Rows, usize)> {
        self.exempt.iter().enumerate().filter(move |(_, left)| left.binary_search(&body).is_err()).map(|(p, _)| (&self.rows, p))
    }
}

// The funnel's rounds as `surface` packs them: boxes whose corners lie on them.
fn rounds(mouth_m: f64, depth_m: f64) -> Vec<f64> {
    let mut out = Vec::with_capacity(ROUNDS.len() * VOLUME_LEN);
    for [from, to, wide] in ROUNDS {
        let side = wide * mouth_m * std::f64::consts::FRAC_1_SQRT_2;
        out.extend([0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0]);
        out.extend([0.5 * (from + to) * depth_m, side, side, 0.5 * (to - from) * depth_m]);
    }
    out
}
