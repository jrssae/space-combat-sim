// The ram resolver's swept test, shape by shape (M10-T68; GDScript before, M3-T04, M4-T34). GJK on the Minkowski difference
// between the moving volume swept along its displacement and the other volume: exact (an edge is round to a moving sphere,
// never a grown square corner) and the same cost at any speed. The mover's rotation during the move is ignored.
// Engine-free: the shell (`ram_sweep_rows.rs`) keeps each hull's volumes and hands two hulls' poses over.
//
// Bit for bit the GDScript test it replaces: Godot's 32-bit vector maths op for op (`v3`), GDScript's 64-bit scalars where
// it held them (radii, reaches, the sphere test), and the same order of volumes, so the first pair of volumes that rams is
// the same pair and the hit point the same bits.
//
// A capital holds hundreds of volumes (an Omega 383, M10-T68), and a fighter launched from its bay sits inside its box for
// many ticks. Each hull keeps a tree over its volumes, built once, so a pair visits only the volumes near the other hull:
// the tree only skips volumes the exact tests would reject, and the survivors are tested in index order, so the answer
// never changes.
use godot::builtin::{Basis, Vector3};

use crate::v3::{add, col_a, col_b, col_c, cross, dot, length, length_squared, maxf, neg, scale, sub, xform};

/// Numbers per volume in the flat form the shell receives (`RamResolver._flat_volumes`).
pub const VOLUME_LEN: usize = 31;
/// `RamResolver.SWEEP_CULL_PAD_M`: room round the early rejects, far above the rounding of a placed volume's bounds.
pub const SWEEP_CULL_PAD_M: f64 = 0.05;
// GJK steps before calling it no meeting; boxes and capsules converge in a handful.
const MAX_ITERATIONS: usize = 32;
// Volumes per leaf of a hull's tree: below this a list is as quick as a tree.
const LEAF_SIZE: usize = 4;
// Room the tree's 64-bit cull keeps for the exact test's 32-bit sums: metres, and a share of how far out the numbers sit.
const CULL_PAD_M: f64 = 1e-3;
const CULL_PAD_REL: f64 = 1e-5;

const LEFT: Vector3 = Vector3::new(-1.0, 0.0, 0.0);
const RIGHT: Vector3 = Vector3::new(1.0, 0.0, 0.0);
const DOWN: Vector3 = Vector3::new(0.0, -1.0, 0.0);
const UP: Vector3 = Vector3::new(0.0, 1.0, 0.0);
const FORWARD: Vector3 = Vector3::new(0.0, 0.0, -1.0);
const BACK: Vector3 = Vector3::new(0.0, 0.0, 1.0);

/// Godot's `AABB` as GDScript uses it here: merge and intersect with the engine's own sums and comparisons.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Box3 {
    pub position: Vector3,
    pub size: Vector3,
}

impl Box3 {
    fn end(&self) -> Vector3 {
        add(self.position, self.size)
    }

    /// `AABB.merge`.
    pub fn merge(&self, b: &Box3) -> Box3 {
        let (beg_1, beg_2, end_1, end_2) = (self.position, b.position, self.end(), b.end());
        let lo = |p: f32, q: f32| if p < q { p } else { q };
        let hi = |p: f32, q: f32| if p > q { p } else { q };
        let min = Vector3::new(lo(beg_1.x, beg_2.x), lo(beg_1.y, beg_2.y), lo(beg_1.z, beg_2.z));
        let max = Vector3::new(hi(end_1.x, end_2.x), hi(end_1.y, end_2.y), hi(end_1.z, end_2.z));
        Box3 { position: min, size: sub(max, min) }
    }

    /// `AABB.intersects`: the edges excluded, and anything not a number never rejects.
    pub fn intersects(&self, b: &Box3) -> bool {
        let (end, end_b) = (self.end(), b.end());
        !(self.position.x >= end_b.x
            || end.x <= b.position.x
            || self.position.y >= end_b.y
            || end.y <= b.position.y
            || self.position.z >= end_b.z
            || end.z <= b.position.z)
    }

    /// This box swept along `step`.
    pub fn swept(&self, step: Vector3) -> Box3 {
        self.merge(&Box3 { position: add(self.position, step), size: self.size })
    }
}

/// `ConvexSweep.Convex`: a box (`axes`, `half`) or a capsule (`p0`, `p1`, `radius`) placed in some frame.
#[derive(Clone, Copy, Debug)]
pub struct Convex {
    pub is_box: bool,
    pub empty: bool,
    pub centre: Vector3,
    pub axes: Basis,
    pub half: Vector3,
    pub p0: Vector3,
    pub p1: Vector3,
    pub radius: f64,
    pub reach: f64,
    pub bounds: Box3,
}

impl Convex {
    /// One volume from its flat form (`VOLUME_LEN` numbers; `None` for a short slice).
    pub fn from_flat(f: &[f64]) -> Option<Convex> {
        if f.len() < VOLUME_LEN {
            return None;
        }
        let v = |k: usize| Vector3::new(f[k] as f32, f[k + 1] as f32, f[k + 2] as f32);
        Some(Convex {
            is_box: f[0] != 0.0,
            empty: f[1] != 0.0,
            centre: v(2),
            axes: Basis { rows: [v(5), v(8), v(11)] },
            half: v(14),
            p0: v(17),
            p1: v(20),
            radius: f[23],
            reach: f[24],
            bounds: Box3 { position: v(25), size: v(28) },
        })
    }

    /// `Convex.placed`: this volume moved by the rigid motion `rot`, `origin`.
    pub fn placed(&self, rot: &Basis, origin: Vector3) -> Convex {
        let mut out = Convex {
            centre: transform(rot, origin, self.centre),
            axes: basis_mul(rot, &self.axes),
            p0: transform(rot, origin, self.p0),
            p1: transform(rot, origin, self.p1),
            ..*self
        };
        out.bounds = out.bound();
        out
    }

    fn bound(&self) -> Box3 {
        let low = Vector3::new(self.support(LEFT).x, self.support(DOWN).y, self.support(FORWARD).z);
        let high = Vector3::new(self.support(RIGHT).x, self.support(UP).y, self.support(BACK).z);
        Box3 { position: low, size: sub(high, low) }
    }

    /// The point of the volume farthest along `n`.
    pub fn support(&self, n: Vector3) -> Vector3 {
        if self.is_box {
            let (ax, ay, az) = (col_a(&self.axes), col_b(&self.axes), col_c(&self.axes));
            let side = |axis: Vector3, half: f32| if dot(axis, n) >= 0.0 { half } else { -half };
            let p = add(self.centre, scale(ax, side(ax, self.half.x)));
            let p = add(p, scale(ay, side(ay, self.half.y)));
            return add(p, scale(az, side(az, self.half.z)));
        }
        let end = if dot(sub(self.p1, self.p0), n) >= 0.0 { self.p1 } else { self.p0 };
        let n_length = f64::from(length(n));
        if n_length > 0.0 {
            add(end, scale(n, (self.radius / n_length) as f32))
        } else {
            end
        }
    }
}

/// `Transform3D(rot, origin) * v`.
fn transform(rot: &Basis, origin: Vector3, v: Vector3) -> Vector3 {
    let r = xform(rot, v);
    Vector3::new(r.x + origin.x, r.y + origin.y, r.z + origin.z)
}

/// `a * b` for two bases, in the engine's order: entry (r, c) is `b`'s column c dotted with `a`'s row r.
fn basis_mul(a: &Basis, b: &Basis) -> Basis {
    let row = |r: Vector3| {
        Vector3::new(
            b.rows[0].x * r.x + b.rows[1].x * r.y + b.rows[2].x * r.z,
            b.rows[0].y * r.x + b.rows[1].y * r.y + b.rows[2].y * r.z,
            b.rows[0].z * r.x + b.rows[1].z * r.y + b.rows[2].z * r.z,
        )
    };
    Basis { rows: [row(a.rows[0]), row(a.rows[1]), row(a.rows[2])] }
}

fn transposed(b: &Basis) -> Basis {
    Basis { rows: [col_a(b), col_b(b), col_c(b)] }
}

/// `SweepMath.segment_sphere`: the fraction (0..1) of `a` to `b` where it first enters the sphere round `c`, 0 when it starts
/// inside, -1 when it never enters. In 64 bits, as GDScript computes it; a number that is not one never enters.
#[allow(clippy::neg_cmp_op_on_partial_ord)]
pub fn segment_sphere(a: Vector3, b: Vector3, c: Vector3, r: f64) -> f64 {
    let r_pos = maxf(r, 0.0);
    let mx = f64::from(a.x) - f64::from(c.x);
    let my = f64::from(a.y) - f64::from(c.y);
    let mz = f64::from(a.z) - f64::from(c.z);
    let cc = mx * mx + my * my + mz * mz - r_pos * r_pos;
    if cc <= 0.0 {
        return 0.0;
    }
    let dx = f64::from(b.x) - f64::from(a.x);
    let dy = f64::from(b.y) - f64::from(a.y);
    let dz = f64::from(b.z) - f64::from(a.z);
    let qa = dx * dx + dy * dy + dz * dz;
    if qa <= 0.0 {
        return -1.0;
    }
    let qb = 2.0 * (mx * dx + my * dy + mz * dz);
    if !(qb < 0.0) {
        return -1.0;
    }
    let disc = qb * qb - 4.0 * qa * cc;
    if !(disc >= 0.0) {
        return -1.0;
    }
    let t = 2.0 * cc / (-qb + disc.sqrt());
    if (0.0..=1.0).contains(&t) {
        t
    } else {
        -1.0
    }
}

/// When `a`'s bounding sphere, moved by `step`, first reaches `b`'s; -1 for never.
pub fn spheres_meet(a: &Convex, step: Vector3, b: &Convex) -> f64 {
    segment_sphere(a.centre, add(a.centre, step), b.centre, a.reach + b.reach)
}

/// `RamResolver._sphere_reaches`: whether a sphere round `centre`, swept by `step` and padded, can reach `target`.
pub fn sphere_reaches(centre: Vector3, radius: f64, step: Vector3, target: &Box3) -> bool {
    let r = (radius + SWEEP_CULL_PAD_M) as f32;
    let grow = Vector3::new(r, r, r);
    let held = Box3 { position: sub(centre, grow), size: scale(grow, 2.0) };
    held.swept(step).intersects(target)
}

// The GJK simplex, newest point last.
struct Simplex {
    p: [Vector3; 4],
    n: usize,
}

impl Simplex {
    fn set(&mut self, points: &[Vector3]) {
        self.p[..points.len()].copy_from_slice(points);
        self.n = points.len();
    }
}

/// Whether `a`, moved in a straight line by `step`, overlaps `b` at some point of the move.
pub fn overlaps(a: &Convex, step: Vector3, b: &Convex) -> bool {
    if a.empty || b.empty {
        return false;
    }
    let mut direction = sub(sub(b.centre, a.centre), scale(step, 0.5));
    if f64::from(length_squared(direction)) < 1e-12 {
        direction = RIGHT;
    }
    let first = difference_support(a, step, b, direction);
    let mut simplex = Simplex { p: [first; 4], n: 1 };
    direction = neg(first);
    for _ in 0..MAX_ITERATIONS {
        if f64::from(length_squared(direction)) < 1e-14 {
            return true; // the origin is on the simplex: touching
        }
        let point = difference_support(a, step, b, direction);
        if dot(point, direction) < 0.0 {
            return false; // nothing of the difference reaches the origin
        }
        simplex.p[simplex.n] = point;
        simplex.n += 1;
        direction = evolve(&mut simplex);
        if direction == Vector3::ZERO {
            return true; // the simplex holds the origin
        }
    }
    false
}

// Support of the Minkowski difference (`a` swept along `step`) - `b`.
fn difference_support(a: &Convex, step: Vector3, b: &Convex, n: Vector3) -> Vector3 {
    let mut p = a.support(n);
    if dot(step, n) > 0.0 {
        p = add(p, step);
    }
    sub(p, b.support(neg(n)))
}

// One GJK step: keeps the part of the simplex nearest the origin and gives the next search direction, zero when it holds
// the origin.
fn evolve(s: &mut Simplex) -> Vector3 {
    match s.n {
        2 => line(s),
        3 => triangle(s),
        _ => tetrahedron(s),
    }
}

fn line(s: &mut Simplex) -> Vector3 {
    let (a, b) = (s.p[1], s.p[0]);
    let ab = sub(b, a);
    let ao = neg(a);
    if dot(ab, ao) > 0.0 {
        return cross(cross(ab, ao), ab);
    }
    s.set(&[a]);
    ao
}

fn triangle(s: &mut Simplex) -> Vector3 {
    let (a, b, c) = (s.p[2], s.p[1], s.p[0]);
    let ab = sub(b, a);
    let ac = sub(c, a);
    let ao = neg(a);
    let abc = cross(ab, ac);
    if dot(cross(abc, ac), ao) > 0.0 {
        if dot(ac, ao) > 0.0 {
            s.set(&[c, a]);
            return cross(cross(ac, ao), ac);
        }
        s.set(&[b, a]);
        return line(s);
    }
    if dot(cross(ab, abc), ao) > 0.0 {
        s.set(&[b, a]);
        return line(s);
    }
    let side = f64::from(dot(abc, ao));
    if side > 0.0 {
        return abc;
    }
    if side < 0.0 {
        s.set(&[b, c, a]); // wound so that the normal faces the origin
        return neg(abc);
    }
    Vector3::ZERO
}

fn tetrahedron(s: &mut Simplex) -> Vector3 {
    let (a, b, c, d) = (s.p[3], s.p[2], s.p[1], s.p[0]);
    let ao = neg(a);
    if dot(cross(sub(b, a), sub(c, a)), ao) > 0.0 {
        s.set(&[c, b, a]);
        return triangle(s);
    }
    if dot(cross(sub(c, a), sub(d, a)), ao) > 0.0 {
        s.set(&[d, c, a]);
        return triangle(s);
    }
    if dot(cross(sub(d, a), sub(b, a)), ao) > 0.0 {
        s.set(&[b, d, a]);
        return triangle(s);
    }
    Vector3::ZERO
}

// One branch of a hull's tree: the volumes `order[start..start + count]` below it (a leaf), or two children. Two boxes
// hold everything below: the volumes' 32-bit bounds and, in 64 bits, their bounding spheres.
#[derive(Clone, Copy)]
struct Branch {
    bounds_lo: [f32; 3],
    bounds_hi: [f32; 3],
    sphere_lo: [f64; 3],
    sphere_hi: [f64; 3],
    // Something below is not a number: never skipped.
    open: bool,
    start: u32,
    count: u32,
    left: u32,
    right: u32,
}

/// A hull as the swept test reads it: its bounding radius, its box (`Damageable.ram_bounds`), its volumes whole and shrunk
/// to their ram depth (`ram_volumes`, `ram_cores`, in the body frame), and the tree over them.
pub struct Hull {
    pub radius: f64,
    pub bounds: Box3,
    pub volumes: Vec<Convex>,
    pub cores: Vec<Convex>,
    branches: Vec<Branch>,
    order: Vec<u32>,
    // The largest distance of any volume's sphere from the body origin, for the cull's rounding room.
    extent: f64,
}

impl Hull {
    /// A hull from its volumes (`cores` one per volume); the tree is built here, once.
    pub fn new(radius: f64, bounds: Box3, volumes: Vec<Convex>, cores: Vec<Convex>) -> Hull {
        let mut hull = Hull {
            radius,
            bounds,
            volumes,
            cores,
            branches: Vec::new(),
            order: Vec::new(),
            extent: 0.0,
        };
        hull.order = (0..hull.volumes.len() as u32).collect();
        for v in &hull.volumes {
            let far = f64::from(v.centre.x.abs().max(v.centre.y.abs()).max(v.centre.z.abs())) + v.reach.abs();
            hull.extent = hull.extent.max(far);
        }
        if !hull.volumes.is_empty() {
            hull.build(0, hull.volumes.len());
        }
        hull
    }

    /// A hull from the flat form; `None` when the two lists do not pair up.
    pub fn from_flat(radius: f64, bounds: Box3, volumes: &[f64], cores: &[f64]) -> Option<Hull> {
        if !volumes.len().is_multiple_of(VOLUME_LEN) || volumes.len() != cores.len() {
            return None;
        }
        let read = |flat: &[f64]| -> Option<Vec<Convex>> { flat.chunks_exact(VOLUME_LEN).map(Convex::from_flat).collect() };
        Some(Hull::new(radius, bounds, read(volumes)?, read(cores)?))
    }

    // Builds the branch over `order[start..end]` and those below it; its index.
    fn build(&mut self, start: usize, end: usize) -> u32 {
        let at = self.branches.len() as u32;
        self.branches.push(self.boxed(start, end));
        if end - start > LEAF_SIZE {
            // Split at the median along the widest spread of the centres.
            let (mut lo, mut hi) = ([f64::INFINITY; 3], [f64::NEG_INFINITY; 3]);
            for &i in &self.order[start..end] {
                let c = self.volumes[i as usize].centre;
                for (k, v) in [c.x, c.y, c.z].into_iter().enumerate() {
                    lo[k] = lo[k].min(f64::from(v));
                    hi[k] = hi[k].max(f64::from(v));
                }
            }
            let axis = (0..3).max_by(|&a, &b| (hi[a] - lo[a]).total_cmp(&(hi[b] - lo[b]))).unwrap_or(0);
            let volumes = &self.volumes;
            let key = |i: u32| {
                let c = volumes[i as usize].centre;
                f64::from([c.x, c.y, c.z][axis])
            };
            self.order[start..end].sort_by(|&a, &b| key(a).total_cmp(&key(b)).then(a.cmp(&b)));
            let mid = start + (end - start) / 2;
            let left = self.build(start, mid);
            let right = self.build(mid, end);
            let branch = &mut self.branches[at as usize];
            branch.count = 0;
            branch.left = left;
            branch.right = right;
        }
        at
    }

    // The boxes round `order[start..end]`, as a leaf.
    fn boxed(&self, start: usize, end: usize) -> Branch {
        let mut b = Branch {
            bounds_lo: [f32::INFINITY; 3],
            bounds_hi: [f32::NEG_INFINITY; 3],
            sphere_lo: [f64::INFINITY; 3],
            sphere_hi: [f64::NEG_INFINITY; 3],
            open: false,
            start: start as u32,
            count: (end - start) as u32,
            left: 0,
            right: 0,
        };
        for &i in &self.order[start..end] {
            let v = &self.volumes[i as usize];
            let (pos, end_at) = (v.bounds.position, v.bounds.end());
            let c = [v.centre.x, v.centre.y, v.centre.z];
            for k in 0..3 {
                let (p, e) = ([pos.x, pos.y, pos.z][k], [end_at.x, end_at.y, end_at.z][k]);
                b.open |= p.is_nan() || e.is_nan() || c[k].is_nan() || v.reach.is_nan();
                b.bounds_lo[k] = b.bounds_lo[k].min(p);
                b.bounds_hi[k] = b.bounds_hi[k].max(e);
                b.sphere_lo[k] = b.sphere_lo[k].min(f64::from(c[k]) - v.reach.abs());
                b.sphere_hi[k] = b.sphere_hi[k].max(f64::from(c[k]) + v.reach.abs());
            }
        }
        b
    }

    /// Every volume whose bounds `query` could intersect (`Box3::intersects`), in index order, into `out`.
    pub fn near_box(&self, query: &Box3, stack: &mut Vec<u32>, out: &mut Vec<u32>) {
        out.clear();
        if self.branches.is_empty() {
            return;
        }
        let (q_lo, q_hi) = (query.position, query.end());
        stack.clear();
        stack.push(0);
        while let Some(at) = stack.pop() {
            let b = &self.branches[at as usize];
            // The exact test's rejects, against a box that holds every volume below: nothing it lets on is skipped.
            let apart = q_lo.x >= b.bounds_hi[0]
                || q_hi.x <= b.bounds_lo[0]
                || q_lo.y >= b.bounds_hi[1]
                || q_hi.y <= b.bounds_lo[1]
                || q_lo.z >= b.bounds_hi[2]
                || q_hi.z <= b.bounds_lo[2];
            if apart && !b.open {
                continue;
            }
            self.descend(b, stack, out);
        }
        out.sort_unstable();
    }

    /// Every volume whose bounding sphere, placed by `rot` and `origin` and swept by `step`, could reach `target` (the test
    /// `sphere_reaches` makes per volume), in index order, into `out`. In 64 bits with room for the 32-bit sums.
    pub fn near_sphere(
        &self,
        rot: &Basis,
        origin: Vector3,
        step: Vector3,
        target: &Box3,
        stack: &mut Vec<u32>,
        out: &mut Vec<u32>,
    ) {
        out.clear();
        if self.branches.is_empty() {
            return;
        }
        let wide = |v: Vector3| [f64::from(v.x), f64::from(v.y), f64::from(v.z)];
        let (o, s) = (wide(origin), wide(step));
        let (t_lo, t_hi) = (wide(target.position), wide(target.end()));
        let r = [wide(rot.rows[0]), wide(rot.rows[1]), wide(rot.rows[2])];
        let far = [o, s, t_lo, t_hi].iter().flatten().fold(self.extent, |m, v| m.max(v.abs()));
        let pad = SWEEP_CULL_PAD_M + CULL_PAD_M + CULL_PAD_REL * far * 4.0;
        if !(pad.is_finite() && r.iter().flatten().all(|v| v.is_finite())) {
            stack.clear();
            out.extend(0..self.volumes.len() as u32); // not a number anywhere: the exact tests decide
            return;
        }
        stack.clear();
        stack.push(0);
        while let Some(at) = stack.pop() {
            let b = &self.branches[at as usize];
            let mut apart = false;
            for k in 0..3 {
                // The branch's sphere box placed in the target's frame, boxed, swept and padded, along axis k.
                let mut centre = o[k];
                let mut half = 0.0;
                for (c, &e) in r[k].iter().enumerate() {
                    centre += e * (b.sphere_lo[c] + b.sphere_hi[c]) * 0.5;
                    half += e.abs() * (b.sphere_hi[c] - b.sphere_lo[c]) * 0.5;
                }
                let lo = centre - half + s[k].min(0.0) - pad;
                let hi = centre + half + s[k].max(0.0) + pad;
                apart |= lo >= t_hi[k] || hi <= t_lo[k];
            }
            if apart && !b.open {
                continue;
            }
            self.descend(b, stack, out);
        }
        out.sort_unstable();
    }

    fn descend(&self, b: &Branch, stack: &mut Vec<u32>, out: &mut Vec<u32>) {
        if b.count > 0 {
            out.extend_from_slice(&self.order[b.start as usize..(b.start + b.count) as usize]);
        } else {
            stack.push(b.left);
            stack.push(b.right);
        }
    }
}

/// One hull of a pair as `RamResolver._hull` gives it: its basis and where it starts and ends the tick.
pub struct Pose {
    pub basis: Basis,
    pub start: Vector3,
    pub end: Vector3,
}

/// The lists one sweep reuses.
#[derive(Default)]
pub struct Scratch {
    stack: Vec<u32>,
    outer: Vec<u32>,
    inner: Vec<u32>,
}

/// What one sweep found: the World-local point between the two volumes that rammed (`None` for no ram), and how many of
/// the first hull's volumes it placed in the second's frame (`RamResolver.volumes_placed`).
pub struct Swept {
    pub point: Option<Vector3>,
    pub placed: u64,
}

/// `RamResolver._sweep_pair`: whether some point of `mine` comes at least the ram depth inside `theirs` over the tick, or
/// the other way round (`deep`), or touches it at all (not `deep`: a prop). Worked in `theirs`' frame at the tick's start,
/// `mine` moving relative to it in a straight line; the first pair of volumes, in index order, that rams decides.
pub fn sweep_pair(mine: &Hull, at: &Pose, theirs: &Hull, their_at: &Pose, deep: bool, s: &mut Scratch) -> Swept {
    let mut out = Swept { point: None, placed: 0 };
    let to_second = transposed(&their_at.basis);
    let second_move = sub(their_at.end, their_at.start);
    let start = xform(&to_second, sub(at.start, their_at.start));
    let step = xform(&to_second, sub(sub(at.end, at.start), second_move));
    if segment_sphere(start, add(start, step), Vector3::ZERO, mine.radius + theirs.radius) < 0.0 {
        return out; // the bodies never come near each other this tick
    }
    if !sphere_reaches(start, mine.radius, step, &theirs.bounds) {
        return out; // no volume of this body can reach the other's box (M4-T34)
    }
    let rot = basis_mul(&to_second, &at.basis);
    mine.near_sphere(&rot, start, step, &theirs.bounds, &mut s.stack, &mut s.outer);
    for &i in &s.outer {
        let i = i as usize;
        let volume = &mine.volumes[i];
        if !sphere_reaches(transform(&rot, start, volume.centre), volume.reach, step, &theirs.bounds) {
            continue; // this volume cannot either
        }
        out.placed += 1;
        let a = volume.placed(&rot, start);
        let swept = a.bounds.swept(step);
        if !swept.intersects(&theirs.bounds) {
            continue;
        }
        theirs.near_box(&swept, &mut s.stack, &mut s.inner);
        let mut a_core: Option<Convex> = None;
        for &j in &s.inner {
            let j = j as usize;
            let b = &theirs.volumes[j];
            if !swept.intersects(&b.bounds) || !overlaps(&a, step, b) {
                continue;
            }
            if deep {
                let core = *a_core.get_or_insert_with(|| mine.cores[i].placed(&rot, start));
                if !(overlaps(&a, step, &theirs.cores[j]) || overlaps(&core, step, b)) {
                    continue; // they touch, but not that deep: Jolt's
                }
            }
            let t = maxf(spheres_meet(&a, step, b), 0.0) as f32;
            let between = scale(add(add(a.centre, scale(step, t)), b.centre), 0.5);
            out.point = Some(add(add(their_at.start, scale(second_move, t)), xform(&their_at.basis, between)));
            return out;
        }
    }
    out
}

#[cfg(test)]
mod tests;
