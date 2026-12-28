// A station's outline on the player's radar: its hull drawn where the display puts each part of it, so the mark lies as the station
// lies, grows as it nears, and its near edge is as far from the center as the hull is. A big hull's parts are at very different
// ranges, so each volume is mapped by its own corners. Engine-free; `radar_hull.rs` is its shell.
use godot::builtin::{Basis, Vector2, Vector3};

use crate::radar_kernel::{LINEAR_RANGE_M, MAX_RANGE_M, radius_for_range, to_unit};
use crate::rows::{Surface, SurfaceVolume};
use crate::surface::{dot3, sub3};
use crate::v3::{col_a, col_b, col_c};

type V = [f64; 3];

/// A volume shorter than this every way is under a pixel or two on the display and is left out, m; so is one inside another.
const LEAST_M: f64 = 150.0;
/// ... or than this share of a smaller station's length, so that it keeps its shape.
const LEAST_SHARE: f64 = 0.1;
/// The most blocks of one piece that are drawn, the longest ones: it is done every frame.
const MOST_BLOCKS: usize = 300;
/// Past the linear 5 km the display bends straight edges: there a volume is cut into parts no longer than this, m.
const PART_M: f64 = 1000.0;
/// ... or than this share of how far off it is.
const PART_SHARE: f64 = 0.15;

/// A volume as the outline keeps it: its box in the body frame.
#[derive(Clone, Debug)]
pub struct Block {
    centre: V,
    axes: [V; 3],
    half: V,
}

impl Block {
    fn of(v: &SurfaceVolume) -> Block {
        // A capsule lies along its y: half its segment, then its radius.
        let half = if v.capsule { [v.half[1], v.half[0] + v.half[1], v.half[1]] } else { v.half };
        Block { centre: v.centre, axes: v.axes, half }
    }

    fn at(&self, u: V) -> V {
        let mut out = self.centre;
        for i in 0..3 {
            for (o, a) in out.iter_mut().zip(self.axes[i]) {
                *o += a * u[i] * self.half[i];
            }
        }
        out
    }

    fn holds(&self, q: V) -> bool {
        let d = sub3(q, self.centre);
        (0..3).all(|i| dot3(d, self.axes[i]).abs() <= self.half[i] + 1e-6)
    }

    fn within(&self, other: &Block) -> bool {
        CORNERS.iter().all(|&c| other.holds(self.at(c)))
    }
}

const CORNERS: [V; 8] = [
    [-1.0, -1.0, -1.0],
    [1.0, -1.0, -1.0],
    [-1.0, 1.0, -1.0],
    [1.0, 1.0, -1.0],
    [-1.0, -1.0, 1.0],
    [1.0, -1.0, 1.0],
    [-1.0, 1.0, 1.0],
    [1.0, 1.0, 1.0],
];

// The longest side of the box round `all`.
fn length(all: &[Block]) -> f64 {
    let side = |i: usize| {
        let ends = all.iter().flat_map(|b| CORNERS.map(|c| b.at(c)[i])).fold((f64::INFINITY, f64::NEG_INFINITY), |(lo, hi), x| (lo.min(x), hi.max(x)));
        ends.1 - ends.0
    };
    if all.is_empty() { 0.0 } else { side(0).max(side(1)).max(side(2)) }
}

/// The blocks of `s` worth drawing.
pub fn blocks(s: &Surface) -> Vec<Block> {
    let mut all: Vec<Block> = s.volumes.iter().map(Block::of).collect();
    let least = LEAST_M.min(LEAST_SHARE * length(&all));
    let longest = |b: &Block| b.half.iter().copied().fold(0.0, f64::max);
    all.retain(|b| 2.0 * longest(b) >= least);
    let mut kept: Vec<Block> = (0..all.len())
        .filter(|&i| !(0..all.len()).any(|j| j != i && all[i].within(&all[j]) && (j < i || !all[j].within(&all[i]))))
        .map(|i| all[i].clone())
        .collect();
    if kept.len() > MOST_BLOCKS {
        kept.sort_by(|a, b| longest(b).total_cmp(&longest(a)));
        kept.truncate(MOST_BLOCKS);
    }
    kept
}

/// The outline: convex polygons on a unit radar (y down), one after another, `counts` points each.
#[derive(Clone, Default, Debug)]
pub struct Outline {
    pub points: Vec<Vector2>,
    pub counts: Vec<i32>,
}

/// Where the display of a ship at `own` with attitude `own_basis` puts World point `at`, on a unit radar; past the sensors on the rim.
fn on_display(own: Vector3, own_basis: &Basis, at: V) -> Vector2 {
    let rel = [at[0] - f64::from(own.x), at[1] - f64::from(own.y), at[2] - f64::from(own.z)];
    let range = dot3(rel, rel).sqrt();
    if range < 1e-6 {
        return Vector2::ZERO;
    }
    let k = radius_for_range(range) / range;
    let along = |c: Vector3| k * dot3(rel, [f64::from(c.x), f64::from(c.y), f64::from(c.z)]);
    let (x, y, z) = (along(col_a(own_basis)), along(col_b(own_basis)), along(col_c(own_basis)));
    let (sx, sy) = to_unit(Vector3::new(x as f32, -z as f32, y as f32));
    Vector2::new(sx, sy)
}

/// Adds the outline of `blocks`, on a body with attitude `basis` at `origin`, as the ship at `own` with attitude `own_basis` sees it.
pub fn add_outline(blocks: &[Block], basis: &Basis, origin: Vector3, own: Vector3, own_basis: &Basis, out: &mut Outline) {
    let world = |q: V| {
        let (a, b, c) = (col_a(basis), col_b(basis), col_c(basis));
        let part = |o: f32, a: f32, b: f32, c: f32| f64::from(o) + f64::from(a) * q[0] + f64::from(b) * q[1] + f64::from(c) * q[2];
        [part(origin.x, a.x, b.x, c.x), part(origin.y, a.y, b.y, c.y), part(origin.z, a.z, b.z, c.z)]
    };
    for block in blocks {
        let off = sub3(world(block.centre), [f64::from(own.x), f64::from(own.y), f64::from(own.z)]);
        let (range, reach) = (dot3(off, off).sqrt(), dot3(block.half, block.half).sqrt());
        let longest = if range + reach > LINEAR_RANGE_M { PART_M.max(PART_SHARE * range.min(MAX_RANGE_M)) } else { f64::INFINITY };
        let cuts = block.half.map(|h| (2.0 * h / longest).ceil().max(1.0) as i32);
        for i in 0..cuts[0] {
            for j in 0..cuts[1] {
                for k in 0..cuts[2] {
                    let corners = CORNERS.map(|c| {
                        let u = |side: f64, n: i32, of: i32| (2.0 * f64::from(n) + 1.0 + side) / f64::from(of) - 1.0;
                        on_display(own, own_basis, world(block.at([u(c[0], i, cuts[0]), u(c[1], j, cuts[1]), u(c[2], k, cuts[2])])))
                    });
                    let before = out.points.len();
                    hull(&corners, &mut out.points);
                    out.counts.push((out.points.len() - before) as i32);
                }
            }
        }
    }
}

/// Appends the convex hull of `points`, in turning order (Andrew's monotone chain); at least one point.
fn hull(points: &[Vector2; 8], out: &mut Vec<Vector2>) {
    let mut sorted = *points;
    sorted.sort_unstable_by(|a, b| a.x.total_cmp(&b.x).then(a.y.total_cmp(&b.y)));
    let turn = |a: Vector2, b: Vector2, c: Vector2| (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);
    let from = out.len();
    let mut chain = |p: Vector2, floor: usize| {
        while out.len() >= floor + 2 && turn(out[out.len() - 2], out[out.len() - 1], p) <= 0.0 {
            out.pop();
        }
        out.push(p);
    };
    sorted.iter().for_each(|&p| chain(p, from));
    // The way back starts at the far end, which stays.
    let mut back: Vec<Vector2> = Vec::with_capacity(8);
    for &p in sorted.iter().rev() {
        while back.len() >= 2 && turn(back[back.len() - 2], back[back.len() - 1], p) <= 0.0 {
            back.pop();
        }
        back.push(p);
    }
    out.extend(back.iter().skip(1).take(back.len().saturating_sub(2)));
}

/// Sides of the ring `clear` keeps free.
const RING_SIDES: usize = 32;

/// Takes what lies within the ring of things level with the ship and `free` off (a share of the radar) out of the outline: no part of
/// the hull is so near, but the display looks down on the sphere and shows what is far above or below the ship too near its middle.
pub fn clear(outline: Outline, free: f32) -> Outline {
    let ring: [Vector2; RING_SIDES] = std::array::from_fn(|k| {
        let angle = std::f64::consts::TAU * k as f64 / RING_SIDES as f64;
        let (x, y) = to_unit(Vector3::new(free * libm::cos(angle) as f32, free * libm::sin(angle) as f32, 0.0));
        Vector2::new(x, y)
    });
    // Each side as the way out over it and how far out it lies; the ring turns against the display's angles, its y being down.
    let sides: [(Vector2, f32); RING_SIDES] = std::array::from_fn(|k| {
        let along = ring[(k + 1) % RING_SIDES] - ring[k];
        let way = Vector2::new(-along.y, along.x);
        (way, way.dot(ring[k]))
    });
    let mut out = Outline::default();
    let mut from = 0;
    for &count in &outline.counts {
        let polygon = &outline.points[from..from + count as usize];
        from += count as usize;
        if sides.iter().any(|&(way, at)| polygon.iter().all(|p| p.dot(way) >= at)) {
            out.points.extend_from_slice(polygon);
            out.counts.push(count);
            continue;
        }
        // Side by side of the ring: the part beyond this one is kept, the rest goes on to the next.
        let mut rest = polygon.to_vec();
        for (way, at) in sides {
            let kept = half(&rest, way, at, true);
            if kept.len() >= 3 {
                out.points.extend_from_slice(&kept);
                out.counts.push(kept.len() as i32);
            }
            rest = half(&rest, way, at, false);
            if rest.len() < 3 {
                break;
            }
        }
    }
    out
}

// The part of a convex polygon farther than `at` along `way`, or nearer.
fn half(polygon: &[Vector2], way: Vector2, at: f32, beyond: bool) -> Vec<Vector2> {
    let side = |p: Vector2| if beyond { p.dot(way) - at } else { at - p.dot(way) };
    let mut out = Vec::with_capacity(polygon.len() + 1);
    for i in 0..polygon.len() {
        let (a, b) = (polygon[i], polygon[(i + 1) % polygon.len()]);
        let (da, db) = (side(a), side(b));
        if da >= 0.0 {
            out.push(a);
        }
        if (da > 0.0 && db < 0.0) || (da < 0.0 && db > 0.0) {
            out.push(a + (b - a) * (da / (da - db)));
        }
    }
    out
}

/// `outline` on a radar of `radius_px` at `centre` as triangles, every polygon grown by `grow_px`: the points and their indices.
/// Drawn grown in the bright color and then plain in the dark one, only the outer edge of the whole stays bright.
pub fn triangles(points: &[Vector2], counts: &[i32], centre: Vector2, radius_px: f32, grow_px: f32) -> (Vec<Vector2>, Vec<i32>) {
    let mut out: Vec<Vector2> = Vec::with_capacity(points.len());
    let mut indices = Vec::with_capacity(3 * points.len());
    let mut from = 0;
    for &count in counts {
        let n = count.max(0) as usize;
        let Some(polygon) = points.get(from..from + n) else {
            break;
        };
        from += n;
        let first = out.len() as i32;
        let at = |i: usize| polygon[i % n] * radius_px + centre;
        for i in 0..n {
            let (before, here, after) = (at(i + n - 1), at(i), at(i + 1));
            out.push(here + outward(before, here, after) * grow_px);
        }
        for i in 1..(n as i32 - 1) {
            indices.extend([first, first + i, first + i + 1]);
        }
    }
    (out, indices)
}

// How far a corner of a hull (in `hull`'s order) moves out when every side moves out by 1; a sharp one's point is cut short.
fn outward(before: Vector2, here: Vector2, after: Vector2) -> Vector2 {
    let normal = |a: Vector2, b: Vector2| {
        let d = b - a;
        if d.length_squared() > 1e-12 { Vector2::new(d.y, -d.x).normalized() } else { Vector2::ZERO }
    };
    let (n1, n2) = (normal(before, here), normal(here, after));
    let sum = n1 + n2;
    if sum.length_squared() < 1e-6 {
        return Vector2::ZERO;
    }
    let mid = sum.normalized();
    mid / mid.dot(n1).max(0.4)
}

#[cfg(test)]
mod tests;
