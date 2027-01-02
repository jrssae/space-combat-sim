// Big hulls with a surface of their own (M7-T06, docs/architecture.md 20.3): the station's frame and drum as boxes and
// capsules in their body's frame. The hit sweep lands bolts on them, avoidance and the fire lane go round them and the
// brains measure ranges to them instead of to a bounding sphere 4 km across; the ram tracker gives a turning one's skin
// its speed. Engine-free: plain data in and out, the row tables and the vector maths only.
use godot::builtin::{Basis, Vector3};

use crate::rows::{Rows, Surface, SurfaceVolume};
use crate::v3::{col_a, col_b, col_c, cross, normalized, scale, sub};

/// Numbers one volume packs into (`ScsSimCore.set_surface`): capsule flag (0 or 1), the volume's own x, y and z axes in
/// the body frame, its centre, its size (a box's half extents; a capsule's half segment, radius, 0).
pub const VOLUME_LEN: usize = 16;

mod inside;
pub mod way;


type V = [f64; 3];

fn wide(v: Vector3) -> V {
    [f64::from(v.x), f64::from(v.y), f64::from(v.z)]
}

pub fn dot3(a: V, b: V) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}

pub fn sub3(a: V, b: V) -> V {
    [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
}

fn add3(a: V, b: V) -> V {
    [a[0] + b[0], a[1] + b[1], a[2] + b[2]]
}

fn scale3(a: V, s: f64) -> V {
    [a[0] * s, a[1] * s, a[2] * s]
}

fn len3(a: V) -> f64 {
    dot3(a, a).sqrt()
}

fn unit3(a: V) -> V {
    let l = len3(a);
    if l > 1e-12 { scale3(a, 1.0 / l) } else { a }
}

/// A surface from packed volumes (`VOLUME_LEN` numbers each; a short tail and a volume that is not finite are dropped)
/// and its spin.
pub fn from_packed(packed: &[f64], spin_rad_s: f64) -> Surface {
    let volumes = packed
        .chunks_exact(VOLUME_LEN)
        .filter(|v| v.iter().all(|x| x.is_finite()))
        .map(|v| {
            let capsule = v[0] != 0.0;
            let half = [v[13].abs(), v[14].abs(), v[15].abs()];
            let mut made = SurfaceVolume {
                capsule,
                axes: [
                    unit3([v[1], v[2], v[3]]),
                    unit3([v[4], v[5], v[6]]),
                    unit3([v[7], v[8], v[9]]),
                ],
                centre: [v[10], v[11], v[12]],
                half,
                reach: if capsule {
                    half[0] + half[1]
                } else {
                    len3(half)
                },
                swept: [0.0; 4],
            };
            made.swept = swept_ring(&made);
            made
        })
        .collect::<Vec<SurfaceVolume>>();
    Surface {
        girth: volumes.iter().map(|v| v.swept[1]).fold(0.0, f64::max),
        reach: volumes.iter().map(|v| len3(v.centre) + v.reach).fold(0.0, f64::max),
        port: false,
        named_by: 0,
        turns: false,
        vital: None,
        volumes,
        hulls: Vec::new(),
        spin_rad_s: if spin_rad_s.is_finite() {
            spin_rad_s
        } else {
            0.0
        },
        middle: Vector3::ZERO,
    }
}

// The distance from the origin to the 2D segment from `a` to `b`.
fn origin_to_segment(a: [f64; 2], b: [f64; 2]) -> f64 {
    let ab = [b[0] - a[0], b[1] - a[1]];
    let len_sq = ab[0] * ab[0] + ab[1] * ab[1];
    let t = if len_sq > 1e-18 {
        (-(a[0] * ab[0] + a[1] * ab[1]) / len_sq).clamp(0.0, 1.0)
    } else {
        0.0
    };
    libm::hypot(a[0] + ab[0] * t, a[1] + ab[1] * t)
}

// The ring volume `v` sweeps about the body's +z (`SurfaceVolume::swept`). A box: from its corners and edges seen along
// the axis (0 inside when the axis passes through it); a capsule: from its segment, grown by its radius.
fn swept_ring(v: &SurfaceVolume) -> [f64; 4] {
    if v.capsule {
        let (h, r) = (v.half[0], v.half[1]);
        let (a, b) = (to_body(v, [0.0, -h, 0.0]), to_body(v, [0.0, h, 0.0]));
        let near = origin_to_segment([a[0], a[1]], [b[0], b[1]]);
        let far = libm::hypot(a[0], a[1]).max(libm::hypot(b[0], b[1]));
        return [(near - r).max(0.0), far + r, a[2].min(b[2]) - r, a[2].max(b[2]) + r];
    }
    let mut corners = [[0.0_f64; 3]; 8];
    for (k, c) in corners.iter_mut().enumerate() {
        let sign = |bit: usize| if k & bit != 0 { 1.0 } else { -1.0 };
        *c = to_body(v, [sign(1) * v.half[0], sign(2) * v.half[1], sign(4) * v.half[2]]);
    }
    let (mut far, mut near) = (0.0_f64, f64::INFINITY);
    let (mut z_lo, mut z_hi) = (f64::INFINITY, f64::NEG_INFINITY);
    for c in &corners {
        far = far.max(libm::hypot(c[0], c[1]));
        z_lo = z_lo.min(c[2]);
        z_hi = z_hi.max(c[2]);
    }
    for i in 0..8 {
        for bit in [1, 2, 4] {
            if i & bit == 0 {
                let (a, b) = (corners[i], corners[i | bit]);
                near = near.min(origin_to_segment([a[0], a[1]], [b[0], b[1]]));
            }
        }
    }
    // The axis passes through the box when some point of it lies on the axis: the axis' line, in the box's own frame,
    // meets the box.
    let on_axis_a = local(v, [0.0, 0.0, z_lo - 1.0]);
    let on_axis_b = local(v, [0.0, 0.0, z_hi + 1.0]);
    if box_entry(on_axis_a, on_axis_b, v.half).is_some() {
        near = 0.0;
    }
    [near, far, z_lo, z_hi]
}

// The ring a convex hull sweeps about the body's +z, from its points: a box fitted to a round part has corners far outside
// it, so the hull's own points give the ring where there is one.
fn swept_ring_of_hull(points: &[V], planes: &[[f64; 4]]) -> [f64; 4] {
    let (mut far, mut near) = (0.0_f64, f64::INFINITY);
    let (mut z_lo, mut z_hi) = (f64::INFINITY, f64::NEG_INFINITY);
    for (i, a) in points.iter().enumerate() {
        far = far.max(libm::hypot(a[0], a[1]));
        z_lo = z_lo.min(a[2]);
        z_hi = z_hi.max(a[2]);
        // Every chord lies in the hull, and seen along the axis the chords cover its outline.
        for b in &points[i + 1..] {
            near = near.min(origin_to_segment([a[0], a[1]], [b[0], b[1]]));
        }
    }
    if hull_entry([0.0, 0.0, z_lo - 1.0], [0.0, 0.0, z_hi + 1.0], planes, 0.0, (0.0, 1.0)).is_some() {
        near = 0.0;
    }
    [near, far, z_lo, z_hi]
}

/// For each volume of spinning row `j` whose swept ring is within `within` m of World point `p`: the ring's nearest point
/// to `p` (World) and the distance. The rings act as one solid with the gaps narrower than `gap` filled, so a ship among
/// them is pushed one way only, the shortest way out (M7-T38: between the drum and the Cobra arms each ring pushed its own
/// way and the pushes cancelled). Inside, the point given lies a hand's breadth from `p`, opposite that way. Nothing for a
/// row without a surface.
pub fn near_swept(
    rows: &Rows,
    j: usize,
    p: Vector3,
    within: f64,
    gap: f64,
    mut each: impl FnMut(Vector3, f64),
) {
    let Some(s) = rows.surface(j) else {
        return;
    };
    let (basis, origin) = (&rows.bases[j], rows.positions[j]);
    let q = into_body(basis, origin, p);
    let r = libm::hypot(q[0], q[1]);
    let radial = if r > 1e-6 { [q[0] / r, q[1] / r] } else { [1.0, 0.0] };
    let out = way_out(&s.volumes, r, q[2], 0.5 * gap.max(0.0)).map(|w| match w {
        Way::Out => [radial[0], radial[1], 0.0],
        Way::In => [-radial[0], -radial[1], 0.0],
        Way::Aft => [0.0, 0.0, 1.0],
        Way::Fore => [0.0, 0.0, -1.0],
    });
    if let Some(dir) = out
        && s.volumes.iter().any(|v| ring_distance(v.swept, r, q[2]) == 0.0)
    {
        each(from_body(basis, origin, sub3(q, scale3(dir, inside::INSIDE_M))), 0.0);
    }
    for v in &s.volumes {
        let [r_lo, r_hi, z_lo, z_hi] = v.swept;
        let (rc, zc) = (r.clamp(r_lo, r_hi), q[2].clamp(z_lo, z_hi));
        let d = libm::hypot(r - rc, q[2] - zc);
        if d > within || d == 0.0 {
            continue;
        }
        let near = [radial[0] * rc, radial[1] * rc, zc];
        // A ring that would push the ship back into the solid (across a gap too narrow to use) is left out.
        if out.is_some_and(|dir| dot3(sub3(q, near), dir) < 0.0) {
            continue;
        }
        each(from_body(basis, origin, near), d);
    }
}

// The ways out of the turning hull's rings, in the order a tie is settled.
#[derive(Clone, Copy, PartialEq, Debug)]
enum Way {
    Out,
    Aft,
    Fore,
    In,
}

// How far the point `r` off the axis, `z` along it, is from the ring `swept` (0 inside it).
fn ring_distance(swept: [f64; 4], r: f64, z: f64) -> f64 {
    let [r_lo, r_hi, z_lo, z_hi] = swept;
    libm::hypot(r - r.clamp(r_lo, r_hi), z - z.clamp(z_lo, z_hi))
}

// The shortest way out of the volumes' rings, each grown by `grow` to close the gaps no ship fits, from the point `r` off
// the axis, `z` along it; none when it is outside them. Inward only into a hole round the axis wide enough to use.
fn way_out(volumes: &[SurfaceVolume], r: f64, z: f64, grow: f64) -> Option<Way> {
    let grown = |v: &SurfaceVolume| {
        let [r_lo, r_hi, z_lo, z_hi] = v.swept;
        let lo = if r_lo - grow <= 0.0 { f64::NEG_INFINITY } else { r_lo - grow };
        [lo, r_hi + grow, z_lo - grow, z_hi + grow]
    };
    let inside = |g: [f64; 4], r: f64, z: f64| r >= g[0] && r <= g[1] && z >= g[2] && z <= g[3];
    if !volumes.iter().any(|v| inside(grown(v), r, z)) {
        return None;
    }
    // Each way: step to the far side of every grown ring the point is in, until it is in none.
    let walk = |start: f64, step: &dyn Fn([f64; 4], f64) -> Option<f64>| {
        let mut t = start;
        loop {
            let next = volumes
                .iter()
                .filter_map(|v| step(grown(v), t))
                .fold(t, |a, b| if (b - start).abs() > (a - start).abs() { b } else { a });
            if next == t {
                return (t - start).abs();
            }
            t = next;
        }
    };
    let out = walk(r, &|g, t| (t >= g[0] && t < g[1] && z >= g[2] && z <= g[3]).then_some(g[1]));
    let aft = walk(z, &|g, t| (t >= g[2] && t < g[3] && r >= g[0] && r <= g[1]).then_some(g[3]));
    let fore = walk(z, &|g, t| (t > g[2] && t <= g[3] && r >= g[0] && r <= g[1]).then_some(g[2]));
    let inward = walk(r, &|g, t| (t > g[0] && t <= g[1] && z >= g[2] && z <= g[3]).then_some(g[0]));
    let mut best = (Way::Out, out);
    for way in [(Way::Aft, aft), (Way::Fore, fore), (Way::In, inward)] {
        if way.1 < best.1 {
            best = way;
        }
    }
    Some(best.0)
}

/// Row `j`'s nearest point to World point `p` as avoidance keeps off it, and how far it is: a turning hull's swept rings
/// (gaps narrower than `gap` filled), any other hull's volumes as they stand. None for a row without a surface.
#[cfg(test)]
pub fn nearest_to_avoid(rows: &Rows, j: usize, p: Vector3, gap: f64) -> Option<(Vector3, f64)> {
    let s = rows.surface(j)?;
    if !s.sweeps() {
        return nearest_of_row(rows, j, p);
    }
    let mut best: Option<(Vector3, f64)> = None;
    near_swept(rows, j, p, f64::INFINITY, gap, |at, d| {
        if best.is_none_or(|(_, b)| d < b) {
            best = Some((at, d));
        }
    });
    best
}

/// Adds convex hulls to `s`'s volumes from `flat`: per hull its volume's index, its point count and the points (body frame),
/// one after another. A hull for a volume that does not exist, or with fewer than four points, is skipped.
pub fn add_hulls(s: &mut Surface, flat: &[f64]) {
    s.hulls.resize(s.volumes.len(), Vec::new());
    let mut at = 0;
    while at + 2 <= flat.len() {
        let (index, count) = (flat[at], flat[at + 1]);
        at += 2;
        if !(index.is_finite() && count.is_finite()) || count < 0.0 {
            return;
        }
        let n = count as usize;
        if at + n * 3 > flat.len() {
            return;
        }
        let points: Vec<V> = flat[at..at + n * 3]
            .chunks_exact(3)
            .map(|p| [p[0], p[1], p[2]])
            .collect();
        at += n * 3;
        let k = index as usize;
        if index >= 0.0 && k < s.volumes.len() && n >= 4 {
            s.hulls[k] = hull_planes(&points);
            s.volumes[k].swept = swept_ring_of_hull(&points, &s.hulls[k]);
        }
        s.girth = s.volumes.iter().map(|v| v.swept[1]).fold(0.0, f64::max);
    }
}

/// Replaces `s`'s volumes from number `from` on with `packed` ones and their `flat` hulls (numbered from the first of these), the
/// rest untouched: a hull's door as it stands now, nothing once it is open.
pub fn set_tail(s: &mut Surface, from: usize, packed: &[f64], flat: &[f64]) {
    let mut tail = from_packed(packed, 0.0);
    add_hulls(&mut tail, flat);
    s.hulls.resize(s.volumes.len(), Vec::new());
    s.volumes.truncate(from);
    s.hulls.truncate(from);
    s.volumes.append(&mut tail.volumes);
    tail.hulls.resize(s.volumes.len() - s.hulls.len(), Vec::new());
    s.hulls.append(&mut tail.hulls);
    s.girth = s.volumes.iter().map(|v| v.swept[1]).fold(0.0, f64::max);
    s.reach = s.volumes.iter().map(|v| len3(v.centre) + v.reach).fold(0.0, f64::max);
}

/// The face planes of the convex hull of `points` (`[nx, ny, nz, d]`, unit normals pointing out): every plane through three
/// of the points that has them all on its inner side, duplicates dropped. Brute force, for the few dozen points a
/// collision hull holds (`collision.py` keeps 32 at most), once when the station is built.
pub fn hull_planes(points: &[V]) -> Vec<[f64; 4]> {
    let n = points.len();
    let mut size = 0.0_f64;
    for p in points {
        size = size.max(len3(sub3(*p, points[0])));
    }
    let eps = 1e-6 * size.max(1.0);
    let mut planes: Vec<[f64; 4]> = Vec::new();
    for i in 0..n {
        for j in (i + 1)..n {
            for k in (j + 1)..n {
                let normal = cross3(sub3(points[j], points[i]), sub3(points[k], points[i]));
                let l = len3(normal);
                if l < eps * eps {
                    continue; // three points in a line
                }
                let mut normal = scale3(normal, 1.0 / l);
                let mut d = dot3(normal, points[i]);
                let (mut above, mut below) = (false, false);
                for p in points {
                    let s = dot3(normal, *p) - d;
                    above |= s > eps;
                    below |= s < -eps;
                }
                if above && below {
                    continue;
                }
                if above {
                    normal = scale3(normal, -1.0);
                    d = -d;
                }
                let same = planes.iter().any(|q| {
                    dot3([q[0], q[1], q[2]], normal) > 1.0 - 1e-9 && (q[3] - d).abs() <= eps
                });
                if !same {
                    planes.push([normal[0], normal[1], normal[2], d]);
                }
            }
        }
    }
    planes
}

fn cross3(a: V, b: V) -> V {
    [
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    ]
}

// Where the body-frame segment from `a` to `b`, looked at from `t0` to `t1` along it, first enters the convex hull of `planes` grown by
// `inflate` on every face, or none; `t0` when it is inside there (Cyrus-Beck).
fn hull_entry(a: V, b: V, planes: &[[f64; 4]], inflate: f64, (mut t0, mut t1): (f64, f64)) -> Option<f64> {
    let d = sub3(b, a);
    for p in planes {
        let n = [p[0], p[1], p[2]];
        let dist = dot3(n, a) - (p[3] + inflate);
        let denom = dot3(n, d);
        if denom.abs() < 1e-15 {
            if dist > 0.0 {
                return None;
            }
            continue;
        }
        let t = -dist / denom;
        if denom < 0.0 {
            t0 = t0.max(t);
        } else {
            t1 = t1.min(t);
        }
        if t0 > t1 {
            return None;
        }
    }
    Some(t0)
}

/// World point `p` in the frame of a body at `origin` turned by `basis` (its columns are its axes), in 64 bits.
pub fn into_body(basis: &Basis, origin: Vector3, p: Vector3) -> V {
    let d = sub3(wide(p), wide(origin));
    [
        dot3(d, wide(col_a(basis))),
        dot3(d, wide(col_b(basis))),
        dot3(d, wide(col_c(basis))),
    ]
}

/// Body-frame point `q` back in the World.
pub fn from_body(basis: &Basis, origin: Vector3, q: V) -> Vector3 {
    let w = add3(
        add3(
            scale3(wide(col_a(basis)), q[0]),
            scale3(wide(col_b(basis)), q[1]),
        ),
        scale3(wide(col_c(basis)), q[2]),
    );
    let o = wide(origin);
    Vector3::new(
        (o[0] + w[0]) as f32,
        (o[1] + w[1]) as f32,
        (o[2] + w[2]) as f32,
    )
}

// `q` (body frame) in the volume's own frame.
fn local(v: &SurfaceVolume, q: V) -> V {
    let d = sub3(q, v.centre);
    [dot3(d, v.axes[0]), dot3(d, v.axes[1]), dot3(d, v.axes[2])]
}

// A point of the volume's own frame in the body frame.
fn to_body(v: &SurfaceVolume, l: V) -> V {
    add3(
        v.centre,
        add3(
            add3(scale3(v.axes[0], l[0]), scale3(v.axes[1], l[1])),
            scale3(v.axes[2], l[2]),
        ),
    )
}

/// How far body-frame point `q` is from volume `v` (0 inside it) and the volume's nearest point to it (body frame).
pub fn nearest_on(v: &SurfaceVolume, q: V) -> (f64, V) {
    let l = local(v, q);
    let near = if v.capsule {
        let (h, r) = (v.half[0], v.half[1]);
        let y = l[1].clamp(-h, h);
        let off = [l[0], l[1] - y, l[2]];
        let d = len3(off);
        if d <= r {
            return (0.0, q);
        }
        let k = r / d;
        [l[0] * k, y + off[1] * k, l[2] * k]
    } else {
        [
            l[0].clamp(-v.half[0], v.half[0]),
            l[1].clamp(-v.half[1], v.half[1]),
            l[2].clamp(-v.half[2], v.half[2]),
        ]
    };
    (len3(sub3(l, near)), to_body(v, near))
}

/// The way out of volume `v` at body-frame point `q` just off it, of length 1; none for a point inside it.
pub fn outward(v: &SurfaceVolume, q: V) -> Option<V> {
    let out = sub3(q, nearest_on(v, q).1);
    let off = len3(out);
    (off > 1e-9).then(|| scale3(out, 1.0 / off))
}

/// The surface's nearest point to body-frame point `q`: its distance, the point and the volume, or none for an empty
/// surface. Ties go to the earlier volume.
pub fn nearest(s: &Surface, q: V) -> Option<(f64, V, usize)> {
    nearest_by(s, q, |k| nearest_on(&s.volumes[k], q))
}

// The nearest of the volumes of `s` to `q` as `of` measures each.
fn nearest_by(s: &Surface, q: V, of: impl Fn(usize) -> (f64, V)) -> Option<(f64, V, usize)> {
    let mut best: Option<(f64, V, usize)> = None;
    for (k, v) in s.volumes.iter().enumerate() {
        // Nothing of a volume is nearer than its centre less its reach.
        if let Some((d, _, _)) = best
            && len3(sub3(q, v.centre)) - v.reach >= d
        {
            continue;
        }
        let (d, p) = of(k);
        if best.is_none_or(|(b, _, _)| d < b) {
            best = Some((d, p, k));
        }
    }
    best
}

/// As `nearest`, on the convex hulls themselves where a volume has one: its box can stand tens of meters off the skin. For a tool that
/// has to touch it; everything else goes by the volumes. A point inside a hull is its own nearest, at 0.
pub fn nearest_skin(s: &Surface, q: V) -> Option<(f64, V)> {
    // The volumes from the nearest on: none past the best hull so far can hold a nearer one.
    let mut order: Vec<(f64, usize, V)> = Vec::with_capacity(s.volumes.len());
    for (k, v) in s.volumes.iter().enumerate() {
        let (d, p) = nearest_on(v, q);
        order.push((d, k, p));
    }
    order.sort_by(|a, b| a.0.total_cmp(&b.0).then(a.1.cmp(&b.1)));
    let mut best: Option<(f64, V)> = None;
    for (d, k, p) in order {
        if best.is_some_and(|(b, _)| d - BOX_SLACK_M >= b) {
            break;
        }
        let (d, p) = match inside::planes_of(s, k) {
            Some(planes) => {
                // The face it is farthest out of: the hull is no nearer than that.
                let (face, out) = inside::farthest_face(planes, q);
                if best.is_some_and(|(b, _)| out >= b) {
                    continue;
                }
                let p = nearest_in_hull(planes, face, q);
                (len3(sub3(p, q)), p)
            }
            None => (d, p),
        };
        if best.is_none_or(|(b, _)| d < b) {
            best = Some((d, p));
        }
    }
    best
}

// A hull may stand this far out of the volume fitted to it, m.
const BOX_SLACK_M: f64 = 2.0;

// The point of the convex hull of `planes` nearest `q`, which is farthest out of plane `face`. It lies on one plane, on two (an edge) or on
// three (a corner): the plane the answer so far is farthest out of joins those, and the few of them that hold it are found anew. Each
// round is farther from `q` than the last, so it ends; the count is only a guard.
fn nearest_in_hull(planes: &[[f64; 4]], face: usize, q: V) -> V {
    let off = |k: usize, p: V| dot3([planes[k][0], planes[k][1], planes[k][2]], p) - planes[k][3];
    let mut p = q;
    let mut held: Vec<usize> = Vec::with_capacity(4);
    let mut next = face;
    for _ in 0..64 {
        if off(next, p) <= 1e-7 || held.contains(&next) {
            break;
        }
        held.push(next);
        let Some((at, by)) = held_by(planes, &held, q) else {
            break;
        };
        p = at;
        held = by;
        next = (0..planes.len()).fold(next, |a, b| if off(b, p) > off(a, p) { b } else { a });
    }
    p
}

// The point nearest `q` inside the up to four planes `of`, and which of them it lies on; none when no choice of them holds it.
fn held_by(planes: &[[f64; 4]], of: &[usize], q: V) -> Option<(V, Vec<usize>)> {
    let normal = |k: usize| [planes[k][0], planes[k][1], planes[k][2]];
    for size in 1..=3_u32 {
        for pick in (1_u32..1 << of.len()).filter(|m| m.count_ones() == size) {
            let on: Vec<usize> = (0..of.len()).filter(|i| pick & (1 << i) != 0).map(|i| of[i]).collect();
            // How far to go in along each normal so that all of `on` are met.
            let mut m = [[0.0_f64; 4]; 3];
            for (r, &i) in on.iter().enumerate() {
                for (c, &j) in on.iter().enumerate() {
                    m[r][c] = dot3(normal(i), normal(j));
                }
                m[r][3] = dot3(normal(i), q) - planes[i][3];
            }
            let Some(way) = solve(&mut m, on.len()) else {
                continue;
            };
            if way[..on.len()].iter().any(|w| *w < 0.0) {
                continue;
            }
            let p = on.iter().zip(way).fold(q, |p, (&k, w)| add3(p, scale3(normal(k), -w)));
            if of.iter().all(|&k| dot3(normal(k), p) - planes[k][3] <= 1e-7) {
                return Some((p, on));
            }
        }
    }
    None
}

// Solves `n` (at most 3) linear equations, the right side in column 3; none when they do not have one answer.
fn solve(m: &mut [[f64; 4]; 3], n: usize) -> Option<[f64; 3]> {
    for c in 0..n {
        let top = (c..n).fold(c, |a, b| if m[b][c].abs() > m[a][c].abs() { b } else { a });
        if m[top][c].abs() < 1e-9 {
            return None;
        }
        m.swap(c, top);
        for r in 0..n {
            if r != c {
                let f = m[r][c] / m[c][c];
                let from = m[c];
                for k in [0, 1, 2, 3] {
                    m[r][k] -= f * from[k];
                }
            }
        }
    }
    let mut out = [0.0; 3];
    for (k, o) in out.iter_mut().enumerate().take(n) {
        *o = m[k][3] / m[k][k];
    }
    Some(out)
}

// The distance from point `p` to the segment from `a` to `b`.
fn segment_point_distance(a: V, b: V, p: V) -> f64 {
    let ab = sub3(b, a);
    let len_sq = dot3(ab, ab);
    let t = if len_sq > 1e-18 {
        (dot3(sub3(p, a), ab) / len_sq).clamp(0.0, 1.0)
    } else {
        0.0
    };
    len3(sub3(add3(a, scale3(ab, t)), p))
}

// Where along the segment from `a` to `b` (0..1) it first enters the box of half extents `half` about the origin, or
// none; 0 when `a` is inside (the slab test, as `SweepMath.segment_box`).
pub fn box_entry(a: V, b: V, half: V) -> Option<f64> {
    box_span(a, b, half).map(|(t0, _)| t0)
}

// The part of that segment inside the box: where it enters and where it leaves, or none.
fn box_span(a: V, b: V, half: V) -> Option<(f64, f64)> {
    let (mut t0, mut t1) = (0.0_f64, 1.0_f64);
    for k in 0..3 {
        let d = b[k] - a[k];
        if d.abs() < 1e-12 {
            if a[k].abs() > half[k] {
                return None;
            }
            continue;
        }
        let (mut near, mut far) = ((-half[k] - a[k]) / d, (half[k] - a[k]) / d);
        if near > far {
            std::mem::swap(&mut near, &mut far);
        }
        t0 = t0.max(near);
        t1 = t1.min(far);
        if t0 > t1 {
            return None;
        }
    }
    Some((t0, t1))
}

// The smallest root in 0..1 of |a + t (b - a) - c|^2 = r^2, or none.
fn sphere_entry(a: V, b: V, c: V, r: f64) -> Option<f64> {
    let d = sub3(b, a);
    let m = sub3(a, c);
    let qa = dot3(d, d);
    let qb = 2.0 * dot3(m, d);
    let qc = dot3(m, m) - r * r;
    if qc <= 0.0 {
        return Some(0.0);
    }
    if qa < 1e-18 {
        return None;
    }
    let disc = qb * qb - 4.0 * qa * qc;
    if disc < 0.0 {
        return None;
    }
    let t = (-qb - disc.sqrt()) / (2.0 * qa);
    (0.0..=1.0).contains(&t).then_some(t)
}

// Where the segment from `a` to `b` first comes within `r` of the axis from (0, -h, 0) to (0, h, 0), or none; 0 when `a`
// already is.
fn capsule_entry(a: V, b: V, h: f64, r: f64) -> Option<f64> {
    if segment_point_distance([0.0, -h, 0.0], [0.0, h, 0.0], a) <= r {
        return Some(0.0);
    }
    let mut best: Option<f64> = None;
    let mut keep = |t: f64| {
        if best.is_none_or(|b| t < b) {
            best = Some(t);
        }
    };
    let d = sub3(b, a);
    let qa = d[0] * d[0] + d[2] * d[2];
    if qa > 1e-18 {
        let qb = 2.0 * (a[0] * d[0] + a[2] * d[2]);
        let qc = a[0] * a[0] + a[2] * a[2] - r * r;
        let disc = qb * qb - 4.0 * qa * qc;
        if disc >= 0.0 {
            let t = (-qb - disc.sqrt()) / (2.0 * qa);
            if (0.0..=1.0).contains(&t) && (a[1] + d[1] * t).abs() <= h {
                keep(t);
            }
        }
    }
    for end in [-h, h] {
        if let Some(t) = sphere_entry(a, b, [0.0, end, 0.0], r) {
            keep(t);
        }
    }
    best
}

// Where the segment first enters the hull `planes` of volume `v` grown by `inflate`: moved out face by face a sharp edge would reach
// many times that, so the grown hull ends where its grown box does.
fn grown_hull_entry(v: &SurfaceVolume, planes: &[[f64; 4]], a: V, b: V, inflate: f64) -> Option<f64> {
    let span = if inflate > 0.0 {
        box_span(local(v, a), local(v, b), v.half.map(|h| h + inflate))?
    } else {
        (0.0, 1.0)
    };
    hull_entry(a, b, planes, inflate, span)
}

/// Where the body-frame segment from `a` to `b` first enters one of the surface's volumes grown by `inflate` (a box on
/// each half extent, a capsule on its radius, a hull on each face): the fraction along it (0 when `a` starts inside one) and that volume, or
/// none. Ties go to the earlier volume.
pub fn sweep(s: &Surface, a: V, b: V, inflate: f64) -> Option<(f64, usize)> {
    let mut best: Option<(f64, usize)> = None;
    let ab = sub3(b, a);
    let len = len3(ab);
    for (k, v) in s.volumes.iter().enumerate() {
        let grown = v.reach + inflate.abs() * 1.8;
        if segment_point_distance(a, b, v.centre) > grown {
            continue; // the grown volume lies within its reach plus the growth at a corner
        }
        // A volume the segment cannot reach before the best entry so far cannot be first (M10-T12: a beam's long line
        // along a hull passes near most of its volumes).
        if let Some((t_best, _)) = best
            && len > 1e-9
            && (dot3(sub3(v.centre, a), ab) / len - grown) / len > t_best
        {
            continue;
        }
        if let Some(planes) = s.hulls.get(k).filter(|p| !p.is_empty()) {
            if let Some(t) = grown_hull_entry(v, planes, a, b, inflate)
                && best.is_none_or(|(b, _)| t < b)
            {
                best = Some((t, k));
            }
            continue;
        }
        let (la, lb) = (local(v, a), local(v, b));
        let t = if v.capsule {
            capsule_entry(la, lb, v.half[0], v.half[1] + inflate)
        } else {
            box_entry(
                la,
                lb,
                [
                    v.half[0] + inflate,
                    v.half[1] + inflate,
                    v.half[2] + inflate,
                ],
            )
        };
        if let Some(t) = t
            && best.is_none_or(|(b, _)| t < b)
        {
            best = Some((t, k));
        }
    }
    best
}

/// Whether the body-frame line from `a` to `b` enters one of the surface's volumes that `a` is not already in (M7-T07): the
/// station's own hull in a grid gun's line of fire, where a gun on its plinth may stand inside a volume's box.
pub fn enters_from_outside(s: &Surface, a: V, b: V) -> bool {
    const STARTS_INSIDE: f64 = 1e-9;
    for (k, v) in s.volumes.iter().enumerate() {
        if segment_point_distance(a, b, v.centre) > v.reach {
            continue;
        }
        let t = if let Some(planes) = s.hulls.get(k).filter(|p| !p.is_empty()) {
            hull_entry(a, b, planes, 0.0, (0.0, 1.0))
        } else {
            let (la, lb) = (local(v, a), local(v, b));
            if v.capsule {
                capsule_entry(la, lb, v.half[0], v.half[1])
            } else {
                box_entry(la, lb, v.half)
            }
        };
        if t.is_some_and(|t| t > STARTS_INSIDE) {
            return true;
        }
    }
    false
}

/// The velocity of World point `point` on a body at `origin` turned by `basis` that spins at `spin_rad_s` about its own
/// +z: the turning drum's skin under a ship that touches it (Q9).
pub fn surface_velocity(
    basis: &Basis,
    origin: Vector3,
    spin_rad_s: f64,
    point: Vector3,
) -> Vector3 {
    let axis = normalized(col_c(basis));
    scale(cross(axis, sub(point, origin)), spin_rad_s as f32)
}

/// Row `j`'s nearest surface point to World point `p` and how far it is, or none for a row without a surface.
pub fn nearest_of_row(rows: &Rows, j: usize, p: Vector3) -> Option<(Vector3, f64)> {
    let s = rows.surface(j)?;
    let (basis, origin) = (&rows.bases[j], rows.positions[j]);
    let q = into_body(basis, origin, p);
    let (d, q, _) = nearest_by(s, q, |k| inside::nearest_solid(s, k, q))?;
    Some((from_body(basis, origin, q), d))
}

/// Whether World point `p` lies past the bow or the stern of row `j`'s surface.
pub fn past_the_ends(rows: &Rows, j: usize, p: Vector3) -> bool {
    let z = into_body(&rows.bases[j], rows.positions[j], p)[2];
    rows.surface(j).is_some_and(|s| {
        s.volumes.iter().all(|v| z < v.swept[2]) || s.volumes.iter().all(|v| z > v.swept[3])
    })
}

/// How far World point `p` is from row `j`'s surface, or `within` when it is no nearer than that; of a piece that turns on its hull
/// (`turning`) from the rings its volumes sweep.
pub fn gap_to(rows: &Rows, j: usize, p: Vector3, turning: bool, within: f64) -> f64 {
    let Some(s) = rows.surface(j) else {
        return within;
    };
    let q = into_body(&rows.bases[j], rows.positions[j], p);
    let r = libm::hypot(q[0], q[1]);
    let mut least = within;
    for (k, v) in s.volumes.iter().enumerate() {
        if turning {
            least = least.min(ring_distance(v.swept, r, q[2]));
        } else if len3(sub3(q, v.centre)) - v.reach < least {
            least = least.min(inside::nearest_solid(s, k, q).0);
        }
    }
    least
}

/// For each volume of row `j` within `within` m of World point `p`: its nearest point to `p` (World) and the distance,
/// in volume order. In the solid the first point given lies a hand's breadth from `p`, opposite the shortest way out of all the volumes
/// it is in, and a volume that would push it back in is left out. Nothing for a row without a surface.
pub fn near_volumes(
    rows: &Rows,
    j: usize,
    p: Vector3,
    within: f64,
    mut each: impl FnMut(Vector3, f64),
) {
    let Some(s) = rows.surface(j) else {
        return;
    };
    let (basis, origin) = (&rows.bases[j], rows.positions[j]);
    let q = into_body(basis, origin, p);
    let out = inside::way_out_of_solid(s, q);
    if let Some(dir) = out {
        each(from_body(basis, origin, sub3(q, scale3(dir, inside::INSIDE_M))), 0.0);
    }
    for (k, v) in s.volumes.iter().enumerate() {
        if len3(sub3(q, v.centre)) - v.reach > within {
            continue;
        }
        let (d, near) = inside::nearest_solid(s, k, q);
        if d <= within && out.is_none_or(|dir| d > 0.0 && dot3(sub3(q, near), dir) >= 0.0) {
            each(from_body(basis, origin, near), d);
        }
    }
}

/// Where a ship at World point `p` moving at `v` (against the hull) first comes within `inflate` of row `j`'s surface in the
/// next `horizon_s` (M7-T38): the time and the outward normal (World) of the face it meets; none when it does not, or is
/// within it already. A turning hull is met where its parts sweep. The face, not the nearest point, is what a ship falling
/// at a thin plate must stop short of: the plate's nearest point may be an edge its way passes wide of.
pub fn path_entry(rows: &Rows, j: usize, p: Vector3, v: Vector3, horizon_s: f64, inflate: f64) -> Option<(f64, Vector3)> {
    let s = rows.surface(j)?;
    let (basis, origin) = (&rows.bases[j], rows.positions[j]);
    let a = into_body(basis, origin, p);
    let d = scale3(into_body(basis, Vector3::ZERO, v), horizon_s);
    let mut best: Option<(f64, V)> = None;
    for (k, v) in s.volumes.iter().enumerate() {
        let hit = if s.sweeps() {
            ring_entry(v.swept, a, d, inflate)
        } else if segment_point_distance(a, add3(a, d), v.centre) > v.reach + inflate * 1.8 {
            None
        } else {
            volume_entry(v, a, d, inflate).or_else(|| inside::hull_face_entry(v, inside::planes_of(s, k)?, a, d, inflate))
        };
        if let Some((t, n)) = hit
            && best.is_none_or(|(b, _)| t < b)
        {
            best = Some((t, n));
        }
    }
    best.map(|(t, n)| (t * horizon_s, from_body(basis, Vector3::ZERO, unit3(n))))
}

// Where the body-frame segment `a` to `a + d` first enters volume `v` grown by `inflate` (0..1, never at 0: already within)
// and the face's outward normal (body frame).
fn volume_entry(v: &SurfaceVolume, a: V, d: V, inflate: f64) -> Option<(f64, V)> {
    let (la, lb) = (local(v, a), local(v, add3(a, d)));
    let along = |t: f64| add3(la, scale3(sub3(lb, la), t));
    let (t, n) = if v.capsule {
        let (h, r) = (v.half[0], v.half[1] + inflate);
        let t = capsule_entry(la, lb, h, r)?;
        let q = along(t);
        (t, [q[0], q[1] - q[1].clamp(-h, h), q[2]])
    } else {
        let half = [v.half[0] + inflate, v.half[1] + inflate, v.half[2] + inflate];
        let t = box_entry(la, lb, half)?;
        let q = along(t);
        let k = (0..3).max_by(|&x, &y| (q[x].abs() / half[x]).total_cmp(&(q[y].abs() / half[y]))).unwrap_or(0);
        let mut n = [0.0; 3];
        n[k] = q[k].signum();
        (t, n)
    };
    if t <= 0.0 {
        return None;
    }
    Some((t, add3(add3(scale3(v.axes[0], n[0]), scale3(v.axes[1], n[1])), scale3(v.axes[2], n[2]))))
}

// Where the body-frame segment `a` to `a + d` first enters the ring `swept` grown by `grow` (0..1, never at 0) and the
// outward normal of the face it comes through: the rim, an end, or the hole's wall.
fn ring_entry(swept: [f64; 4], a: V, d: V, grow: f64) -> Option<(f64, V)> {
    let [r_lo, r_hi, z_lo, z_hi] = swept;
    let (lo, hi, zl, zh) = (r_lo - grow, r_hi + grow, z_lo - grow, z_hi + grow);
    // Along z.
    let (mut t0, mut t1) = (0.0_f64, 1.0_f64);
    let mut face = 0; // 0 none yet, 1 an end, 2 the rim, 3 the hole's wall
    if d[2].abs() < 1e-12 {
        if a[2] < zl || a[2] > zh {
            return None;
        }
    } else {
        let (ta, tb) = ((zl - a[2]) / d[2], (zh - a[2]) / d[2]);
        let (near, far) = if ta < tb { (ta, tb) } else { (tb, ta) };
        if near > t0 {
            t0 = near;
            face = 1;
        }
        t1 = t1.min(far);
    }
    // Inside the rim: r^2 = qa t^2 + qb t + qc <= hi^2.
    let (qa, qb, qc) = (d[0] * d[0] + d[1] * d[1], 2.0 * (a[0] * d[0] + a[1] * d[1]), a[0] * a[0] + a[1] * a[1]);
    let roots = |r: f64| {
        if qa < 1e-12 {
            return if qc <= r * r { Some((f64::NEG_INFINITY, f64::INFINITY)) } else { None };
        }
        let disc = qb * qb - 4.0 * qa * (qc - r * r);
        (disc >= 0.0).then(|| ((-qb - disc.sqrt()) / (2.0 * qa), (-qb + disc.sqrt()) / (2.0 * qa)))
    };
    let (rim0, rim1) = roots(hi)?;
    if rim0 > t0 {
        t0 = rim0;
        face = 2;
    }
    t1 = t1.min(rim1);
    // Out of the hole, when there is one.
    if lo > 0.0
        && let Some((h0, h1)) = roots(lo)
        && h0 < t0
        && t0 < h1
    {
        t0 = h1;
        face = 3;
    }
    if t0 > t1 || t0 <= 0.0 || face == 0 {
        return None;
    }
    let q = add3(a, scale3(d, t0));
    let r = libm::hypot(q[0], q[1]).max(1e-9);
    let n = match face {
        1 => [0.0, 0.0, -d[2].signum()],
        2 => [q[0] / r, q[1] / r, 0.0],
        _ => [-q[0] / r, -q[1] / r, 0.0],
    };
    Some((t0, n))
}

#[cfg(test)]
mod tests;
