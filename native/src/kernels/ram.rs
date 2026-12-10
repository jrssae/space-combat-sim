//! The ram resolver's broad phase on the rows (`ScsRamPhase`; `RamBroadPhase` in GDScript is the reference).
use std::cmp::Ordering;

use godot::builtin::Vector3;

use crate::rows::{FLAG_RIGID, Rows};
use crate::v3::{add, max_cw as max, min_cw as min, scale, sub};

// `RamResolver.MARGIN_M` (and `RamBroadPhase.MARGIN_M`): room round every box, metres.
pub const MARGIN_M: f64 = 1.0;

/// The scratch the pass reuses between ticks.
#[derive(Default)]
pub struct Scratch {
    lows: Vec<Vector3>,
    highs: Vec<Vector3>,
    order: Vec<(f32, u32)>,
    keys: Vec<i64>,
}

/// `RamBroadPhase.pairs` over the hull rows (in their order): hull `i` moves from its position to `position +
/// velocity * delta` through the tick (a prop, which moved itself already, from `position - velocity * delta` to its
/// position) inside its bounding sphere. The pairs as `i * count + j` with `i < j`, ascending, `always` (the same
/// form) added.
pub fn pairs<'a>(
    s: &'a mut Scratch,
    rows: &Rows,
    hull_rows: &[u32],
    delta: f64,
    always: &[i64],
) -> &'a [i64] {
    let count = hull_rows.len();
    s.lows.clear();
    s.highs.clear();
    s.order.clear();
    let dt = delta as f32;
    for (i, &row) in hull_rows.iter().enumerate() {
        let j = row as usize;
        let at = rows.positions[j];
        let step = scale(rows.velocities[j], dt);
        let (start, end) = if rows.flags[j] & FLAG_RIGID != 0 {
            (at, add(at, step))
        } else {
            (sub(at, step), at)
        };
        // `Vector3.ONE * (radius + MARGIN_M)`: the radius as the 32-bit float the resolver packs, then one 32-bit scale.
        let grow_s = (f64::from(rows.radii[j] as f32) + MARGIN_M) as f32;
        let grow = Vector3::new(grow_s, grow_s, grow_s);
        let low = sub(min(start, end), grow);
        s.lows.push(low);
        s.highs.push(add(max(start, end), grow));
        s.order.push((low.x, i as u32));
    }
    s.order.sort_by(|a, b| {
        a.0.partial_cmp(&b.0)
            .unwrap_or(Ordering::Equal)
            .then(a.1.cmp(&b.1))
    });
    s.keys.clear();
    s.keys.extend_from_slice(always);
    let count_i = count as i64;
    for a in 0..count {
        let i = s.order[a].1 as usize;
        let low_i = s.lows[i];
        let high_i = s.highs[i];
        for b in (a + 1)..count {
            let j = s.order[b].1 as usize;
            let low_j = s.lows[j];
            if low_j.x > high_i.x {
                break; // every later box starts farther along x
            }
            let high_j = s.highs[j];
            if low_j.y > high_i.y
                || low_i.y > high_j.y
                || low_j.z > high_i.z
                || low_i.z > high_j.z
            {
                continue;
            }
            let (lo, hi) = if i < j { (i, j) } else { (j, i) };
            s.keys.push(lo as i64 * count_i + hi as i64);
        }
    }
    s.keys.sort_unstable();
    s.keys.dedup();
    &s.keys
}

// Room the reject keeps for the resolver's 32-bit sums: metres, and a share of how far out the two rows sit.
const APART_PAD_M: f64 = 0.05;
const APART_PAD_REL: f64 = 4e-6;

/// Whether rows `a` and `b` stay clearly apart through the tick: their bounding spheres never come within
/// the pad of each other along the tick's relative motion, so the resolver's own sphere test (`RamResolver.
/// _sweep_pair`, in 32 bits and in one hull's frame) is sure to say the same. Never true for a pair that test would
/// pass on: it only spares GDScript the pairs whose answer is no ram.
pub fn clearly_apart(rows: &Rows, a: usize, b: usize, delta: f64) -> bool {
    let wide = |v: Vector3| [f64::from(v.x), f64::from(v.y), f64::from(v.z)];
    // A rigid row is read before its step, a prop after it: both cover `velocity * delta` in the tick.
    let start = |j: usize| {
        let (at, v) = (wide(rows.positions[j]), wide(rows.velocities[j]));
        if rows.flags[j] & FLAG_RIGID != 0 {
            at
        } else {
            [at[0] - v[0] * delta, at[1] - v[1] * delta, at[2] - v[2] * delta]
        }
    };
    let (start_a, start_b) = (start(a), start(b));
    let (v_a, v_b) = (wide(rows.velocities[a]), wide(rows.velocities[b]));
    let mut gap = [0.0; 3];
    let mut step = [0.0; 3];
    let mut far = 0.0;
    for k in 0..3 {
        gap[k] = start_a[k] - start_b[k];
        step[k] = (v_a[k] - v_b[k]) * delta;
        far += start_a[k].abs() + start_b[k].abs() + step[k].abs();
    }
    let along = gap[0] * step[0] + gap[1] * step[1] + gap[2] * step[2];
    let step_sq = step[0] * step[0] + step[1] * step[1] + step[2] * step[2];
    let t = if step_sq > 0.0 {
        (-along / step_sq).clamp(0.0, 1.0)
    } else {
        0.0
    };
    let mut nearest_sq = 0.0;
    for k in 0..3 {
        let d = gap[k] + step[k] * t;
        nearest_sq += d * d;
    }
    let reach = (rows.radii[a] + rows.radii[b]).max(0.0) + APART_PAD_M + APART_PAD_REL * far;
    // A row that is not a number anywhere is left to the resolver.
    nearest_sq.is_finite() && reach.is_finite() && nearest_sq > reach * reach
}

// `RamResolver.SWEEP_CULL_PAD_M`, and the room the reject adds for the resolver's 32-bit sums.
pub const SWEEP_CULL_PAD_M: f64 = 0.05;
const REACH_PAD_M: f64 = 0.02;

/// Whether row `a`'s bounding sphere (`radius_a`) cannot reach row `b`'s box (`low_b` to `high_b`, in `b`'s own
/// frame) through the tick: the resolver's second reject (`RamResolver._sphere_reaches` in `_sweep_pair`,
/// the first hull's sphere swept in the second's frame), with room so that it is never true where that test, in
/// 32 bits, would let the pair on. It spares GDScript a fighter passing a capital's bounding sphere but not its hull.
pub fn cannot_reach(
    rows: &Rows,
    a: usize,
    b: usize,
    delta: f64,
    radius_a: f64,
    low_b: [f64; 3],
    high_b: [f64; 3],
) -> bool {
    let wide = |v: Vector3| [f64::from(v.x), f64::from(v.y), f64::from(v.z)];
    let start = |j: usize| {
        let (at, v) = (wide(rows.positions[j]), wide(rows.velocities[j]));
        if rows.flags[j] & FLAG_RIGID != 0 {
            at
        } else {
            [at[0] - v[0] * delta, at[1] - v[1] * delta, at[2] - v[2] * delta]
        }
    };
    let (start_a, start_b) = (start(a), start(b));
    let (v_a, v_b) = (wide(rows.velocities[a]), wide(rows.velocities[b]));
    let mut gap = [0.0; 3];
    let mut step = [0.0; 3];
    let mut far = 0.0;
    for k in 0..3 {
        gap[k] = start_a[k] - start_b[k];
        step[k] = (v_a[k] - v_b[k]) * delta;
        far += start_a[k].abs() + start_b[k].abs() + step[k].abs();
    }
    let reach = radius_a.abs() + SWEEP_CULL_PAD_M + REACH_PAD_M + APART_PAD_REL * far;
    if !reach.is_finite() {
        return false;
    }
    // Into `b`'s frame: axis k of the box is `b`'s basis column k.
    let basis = &rows.bases[b];
    let columns = [
        [basis.rows[0].x, basis.rows[1].x, basis.rows[2].x],
        [basis.rows[0].y, basis.rows[1].y, basis.rows[2].y],
        [basis.rows[0].z, basis.rows[1].z, basis.rows[2].z],
    ];
    let mut apart = false;
    for (k, column) in columns.iter().enumerate() {
        let axis = [f64::from(column[0]), f64::from(column[1]), f64::from(column[2])];
        let at = gap[0] * axis[0] + gap[1] * axis[1] + gap[2] * axis[2];
        let moved = at + step[0] * axis[0] + step[1] * axis[1] + step[2] * axis[2];
        if !(at.is_finite() && moved.is_finite() && low_b[k] <= high_b[k]) {
            return false; // not a number, or no box: the resolver decides
        }
        apart |= at.min(moved) - reach > high_b[k] || at.max(moved) + reach < low_b[k];
    }
    apart
}
