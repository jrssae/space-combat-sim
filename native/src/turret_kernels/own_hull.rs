//! A ship's own hull in its turrets' line of fire: the hit volumes each turreted ship registers and the test
//! whether a line from a mount crosses one of them, so a turret never fires through the ship it sits on.
use std::collections::HashMap;

use godot::builtin::{Basis, Vector3};

use crate::v3::{add, col_a, col_b, col_c, scale};

use super::{Frame, LINE_LIFT_M};

/// One of a ship's own hit volumes, in its body frame: a box (`half` its half extents) or a capsule along its local y
/// (`half` = [half segment, radius, 0]), placed by `basis` and `origin`; `reach` bounds it from `origin`.
#[derive(Clone, Copy, Debug)]
pub struct Volume {
    pub capsule: bool,
    pub basis: Basis,
    pub origin: Vector3,
    pub half: [f64; 3],
    pub reach: f64,
}

impl Volume {
    /// A box or capsule from its placement and size; `reach` is worked out here.
    pub fn new(capsule: bool, basis: Basis, origin: Vector3, half: [f64; 3]) -> Self {
        let reach = if capsule {
            half[0] + half[1]
        } else {
            (half[0] * half[0] + half[1] * half[1] + half[2] * half[2]).sqrt()
        };
        Volume {
            capsule,
            basis,
            origin,
            half,
            reach,
        }
    }
}

/// How many numbers one volume packs into (`set_turret_hull`): capsule flag, the basis' columns x, y and z, the origin,
/// the size (a box's half extents; a capsule's half segment, radius, 0).
pub const VOLUME_LEN: usize = 16;

/// The turreted ships' own hit volumes by body id, and a version that grows with every change (the job copies on change).
#[derive(Default, Clone)]
pub struct Hulls {
    pub by_body: HashMap<i64, Vec<Volume>>,
    pub version: u64,
}

impl Hulls {
    /// Body `body`'s volumes from packed numbers (`VOLUME_LEN` each); a short tail is dropped.
    pub fn set(&mut self, body: i64, packed: &[f64]) {
        let volumes = packed
            .chunks_exact(VOLUME_LEN)
            .map(|v| {
                let col = |k: usize| Vector3::new(v[k] as f32, v[k + 1] as f32, v[k + 2] as f32);
                Volume::new(
                    v[0] != 0.0,
                    Basis::from_cols(col(1), col(4), col(7)),
                    col(10),
                    [v[13], v[14], v[15]],
                )
            })
            .collect();
        self.by_body.insert(body, volumes);
        self.version += 1;
    }

    /// Forgets body `body`'s volumes: it has no turret left.
    pub fn remove(&mut self, body: i64) {
        if self.by_body.remove(&body).is_some() {
            self.version += 1;
        }
    }

    /// Body `body`'s volumes (none when it has not been given any).
    pub fn of(&self, body: i64) -> &[Volume] {
        HashMap::get(&self.by_body, &body).map_or(&[], |v| v.as_slice())
    }
}

/// Where a mount's line of fire starts: `LINE_LIFT_M` above its base.
pub fn line_start(f: &Frame) -> Vector3 {
    add(f.pivot, scale(f.up, LINE_LIFT_M as f32))
}

/// Whether the ship's own hull lies across the line from `from` to `to` (World frame), the ship at `origin` turned by
/// `basis`: the line passes through one of its volumes that `from` is not already inside (a turret on its pad still
/// fires out of it).
pub fn line_blocked(basis: &Basis, origin: Vector3, from: Vector3, to: Vector3, volumes: &[Volume]) -> bool {
    if volumes.is_empty() {
        return false;
    }
    let a = to_frame(basis, origin, from);
    let b = to_frame(basis, origin, to);
    volumes.iter().any(|v| segment_hits(a, b, v))
}

/// Whether the segment from `a` to `b` (body frame, metres) enters volume `v` from outside it.
pub fn segment_hits(a: [f64; 3], b: [f64; 3], v: &Volume) -> bool {
    let o = [f64::from(v.origin.x), f64::from(v.origin.y), f64::from(v.origin.z)];
    if segment_point_distance(a, b, o) > v.reach {
        return false;
    }
    let la = to_local(v, a);
    let lb = to_local(v, b);
    if v.capsule {
        let (h, r) = (v.half[0], v.half[1]);
        let inside = |p: [f64; 3]| {
            let y = p[1].clamp(-h, h);
            p[0] * p[0] + (p[1] - y) * (p[1] - y) + p[2] * p[2] <= r * r
        };
        if inside(la) {
            return false;
        }
        segment_segment_distance(la, lb, [0.0, -h, 0.0], [0.0, h, 0.0]) <= r
    } else {
        let inside = (0..3).all(|k| la[k].abs() <= v.half[k]);
        !inside && segment_crosses_box(la, lb, v.half).is_some()
    }
}

/// The share of its way from `from` to `to` (World frame) at which a shot of radius `radius` first meets the ship at `origin` turned by
/// `basis`, whose hull is `volumes`: 0 for one inside it already, none for one that passes. On a capsule it is good to a few meters,
/// enough to tell which shot comes first.
pub fn first_hit(basis: &Basis, origin: Vector3, from: Vector3, to: Vector3, radius: f64, volumes: &[Volume]) -> Option<f64> {
    let a = to_frame(basis, origin, from);
    let b = to_frame(basis, origin, to);
    let mut first: Option<f64> = None;
    for v in volumes {
        let o = [f64::from(v.origin.x), f64::from(v.origin.y), f64::from(v.origin.z)];
        if segment_point_distance(a, b, o) > v.reach + 2.0 * radius {
            continue;
        }
        let (la, lb) = (to_local(v, a), to_local(v, b));
        let met = if v.capsule {
            capsule_entry(la, lb, v.half[0], v.half[1] + radius)
        } else {
            segment_crosses_box(la, lb, v.half.map(|h| h + radius))
        };
        if let Some(t) = met
            && first.is_none_or(|f| t < f)
        {
            first = Some(t);
        }
    }
    first
}

// Where the segment from `a` to `b` meets the capsule of half segment `h` and radius `r` along y: its nearest point to the middle less the
// half chord through a ball that wide.
fn capsule_entry(a: [f64; 3], b: [f64; 3], h: f64, r: f64) -> Option<f64> {
    if segment_segment_distance(a, b, [0.0, -h, 0.0], [0.0, h, 0.0]) > r {
        return None;
    }
    let ab = sub3(b, a);
    let len_sq = dot3(ab, ab);
    if len_sq < 1e-12 {
        return Some(0.0);
    }
    Some((-dot3(a, ab) / len_sq - r / len_sq.sqrt()).clamp(0.0, 1.0))
}

// The slab test: the share of the segment from `a` to `b` at which it meets the axis-aligned box of half extents `half` about the origin,
// 0 from inside it, none when it passes.
fn segment_crosses_box(a: [f64; 3], b: [f64; 3], half: [f64; 3]) -> Option<f64> {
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
    Some(t0)
}

// The least distance between segments `p0 p1` and `q0 q1`.
fn segment_segment_distance(p0: [f64; 3], p1: [f64; 3], q0: [f64; 3], q1: [f64; 3]) -> f64 {
    let d1 = sub3(p1, p0);
    let d2 = sub3(q1, q0);
    let r = sub3(p0, q0);
    let (a, e, f) = (dot3(d1, d1), dot3(d2, d2), dot3(d2, r));
    let (s, t);
    if a <= 1e-12 && e <= 1e-12 {
        return dot3(r, r).sqrt();
    }
    if a <= 1e-12 {
        s = 0.0;
        t = (f / e).clamp(0.0, 1.0);
    } else {
        let c = dot3(d1, r);
        if e <= 1e-12 {
            t = 0.0;
            s = (-c / a).clamp(0.0, 1.0);
        } else {
            let b = dot3(d1, d2);
            let denom = a * e - b * b;
            let mut s0 = if denom > 1e-12 { ((b * f - c * e) / denom).clamp(0.0, 1.0) } else { 0.0 };
            let mut t0 = (b * s0 + f) / e;
            if t0 < 0.0 {
                t0 = 0.0;
                s0 = (-c / a).clamp(0.0, 1.0);
            } else if t0 > 1.0 {
                t0 = 1.0;
                s0 = ((b - c) / a).clamp(0.0, 1.0);
            }
            s = s0;
            t = t0;
        }
    }
    let gap = sub3(add3(p0, scale3(d1, s)), add3(q0, scale3(d2, t)));
    dot3(gap, gap).sqrt()
}

// The distance from point `p` to the segment `a b`.
fn segment_point_distance(a: [f64; 3], b: [f64; 3], p: [f64; 3]) -> f64 {
    let ab = sub3(b, a);
    let len_sq = dot3(ab, ab);
    let t = if len_sq > 1e-12 { (dot3(sub3(p, a), ab) / len_sq).clamp(0.0, 1.0) } else { 0.0 };
    let gap = sub3(p, add3(a, scale3(ab, t)));
    dot3(gap, gap).sqrt()
}

// A World point in the ship's body frame (the basis is a rotation, so its transpose undoes it).
fn to_frame(basis: &Basis, origin: Vector3, p: Vector3) -> [f64; 3] {
    let o = [f64::from(origin.x), f64::from(origin.y), f64::from(origin.z)];
    frame_of(basis, o, [f64::from(p.x), f64::from(p.y), f64::from(p.z)])
}

// A body-frame point in a volume's own frame.
fn to_local(v: &Volume, p: [f64; 3]) -> [f64; 3] {
    frame_of(&v.basis, [f64::from(v.origin.x), f64::from(v.origin.y), f64::from(v.origin.z)], p)
}

// `p` less `origin`, read along the basis' columns.
fn frame_of(basis: &Basis, origin: [f64; 3], p: [f64; 3]) -> [f64; 3] {
    let d = sub3(p, origin);
    [col_a(basis), col_b(basis), col_c(basis)].map(|c| d[0] * f64::from(c.x) + d[1] * f64::from(c.y) + d[2] * f64::from(c.z))
}

fn sub3(a: [f64; 3], b: [f64; 3]) -> [f64; 3] {
    [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
}

fn add3(a: [f64; 3], b: [f64; 3]) -> [f64; 3] {
    [a[0] + b[0], a[1] + b[1], a[2] + b[2]]
}

fn scale3(a: [f64; 3], s: f64) -> [f64; 3] {
    [a[0] * s, a[1] * s, a[2] * s]
}

fn dot3(a: [f64; 3], b: [f64; 3]) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
