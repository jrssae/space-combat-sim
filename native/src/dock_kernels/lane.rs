// A bay's lane that bends once: level out of the bay, round a corner, and on another way (the Victory's, over its chin and under its
// bow). Engine-free, as `dock_kernels`. Distances are along the lane from where the craft rests; every lane of a bay is the same curve
// moved beside itself, so craft side by side stay so.
use godot::builtin::{Basis, Vector3};

use crate::v3::{add, cross, dot, length, normalized, scale, sub};

/// Lanes that turn by less than this are straight, rad.
const LEAST_TURN: f64 = 1e-3;

/// Where a lane turns: `way` is the way it runs from there on, `from_m` how far out the rounding begins.
#[derive(Clone, Copy, Debug)]
pub struct Bend {
    pub way: Vector3,
    from_m: f64,
    round_m: f64,
    turn: f64,
    // Across the plane it turns in, and in that plane square to the way out of the bay.
    axis: Vector3,
    aside: Vector3,
}

impl Bend {
    /// A lane out along `out` (unit) whose corner lies `corner_m` out, going on along `way`, rounded with a radius of `round_m` or as much as
    /// there is room for. None when it does not turn.
    pub fn new(out: Vector3, corner_m: f64, way: Vector3, round_m: f64) -> Option<Bend> {
        let way = normalized(way);
        let turn = libm::acos(f64::from(dot(out, way)).clamp(-1.0, 1.0));
        let across = cross(out, way);
        if !(turn > LEAST_TURN && corner_m > 0.0) || length(across) < 1e-6 {
            return None;
        }
        let axis = normalized(across);
        let half = libm::tan(0.5 * turn);
        let round_m = round_m.max(0.0).min(corner_m / half);
        Some(Bend {
            way,
            from_m: corner_m - round_m * half,
            round_m,
            turn,
            axis,
            aside: normalized(cross(axis, out)),
        })
    }

    /// The place `along_m` out on the lane against where it starts, and the turn from the way out of the bay to the way it runs there.
    pub fn at(&self, out: Vector3, along_m: f32) -> (Vector3, Basis) {
        let along = f64::from(along_m);
        let past = along - self.from_m;
        if past <= 0.0 {
            return (scale(out, along_m), Basis::IDENTITY);
        }
        let turned = if self.round_m > 0.0 {
            (past / self.round_m).min(self.turn)
        } else {
            self.turn
        };
        let (s, c) = (libm::sin(turned), libm::cos(turned));
        let bent = add(
            scale(out, (self.from_m + self.round_m * s) as f32),
            scale(self.aside, (self.round_m * (1.0 - c)) as f32),
        );
        let on = (past - self.round_m * self.turn).max(0.0);
        (
            add(bent, scale(self.way, on as f32)),
            about(self.axis, s as f32, c as f32),
        )
    }

    /// How far out along the lane the place nearest to `rel` lies, `rel` against where the lane starts.
    pub fn along(&self, out: Vector3, rel: Vector3) -> f64 {
        let straight = f64::from(dot(rel, out));
        if straight <= self.from_m {
            return straight;
        }
        let end = self
            .at(out, (self.from_m + self.round_m * self.turn) as f32)
            .0;
        let on = f64::from(dot(sub(rel, end), self.way));
        if on >= 0.0 {
            return self.from_m + self.round_m * self.turn + on;
        }
        // Round the corner's center: the angle its place makes there.
        let (x, y) = (
            straight - self.from_m,
            self.round_m - f64::from(dot(rel, self.aside)),
        );
        self.from_m + self.round_m * libm::atan2(x, y).clamp(0.0, self.turn)
    }
}

// The turn about `axis` (unit) with this sine and cosine.
fn about(axis: Vector3, s: f32, c: f32) -> Basis {
    let col = |e: Vector3| {
        add(
            add(scale(e, c), scale(axis, dot(axis, e) * (1.0 - c))),
            scale(cross(axis, e), s),
        )
    };
    Basis::from_cols(
        col(Vector3::new(1.0, 0.0, 0.0)),
        col(Vector3::new(0.0, 1.0, 0.0)),
        col(Vector3::new(0.0, 0.0, 1.0)),
    )
}
