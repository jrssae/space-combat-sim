// A jumpgate as the kernels' tests see it (test builds only): the four arms of the built one, 1.2 km long, round a mouth that is wider
// than it is high.
use std::sync::Arc;

use godot::builtin::{Basis, Vector3};

use crate::rows::{Rows, Surfaces};
use crate::surface::from_packed;

const GATE: i64 = 7000;
/// Half an arm's length, m: along the gate's z from its plane on.
pub const HALF_LONG: f64 = 605.0;

/// One gate at `at`, its departures flying +z.
pub fn gate(at: Vector3) -> Rows {
    // Above and below, then to both sides: the arm's middle, and half its size.
    let arms = [
        ([0.0, 795.0], [134.0, 46.0]),
        ([0.0, -795.0], [134.0, 46.0]),
        ([1235.0, 0.0], [46.0, 134.0]),
        ([-1235.0, 0.0], [46.0, 134.0]),
    ];
    let packed: Vec<f64> = arms
        .iter()
        .flat_map(|(c, h)| [0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, c[0], c[1], HALF_LONG, h[0], h[1], HALF_LONG])
        .collect();
    let made = from_packed(&packed, 0.0);
    let mut rows = Rows::default();
    rows.add_still(GATE, Basis::IDENTITY, at, made.reach);
    rows.surfaces = Some(Arc::new(Surfaces::from_iter([(GATE, Arc::new(made))])));
    rows
}
