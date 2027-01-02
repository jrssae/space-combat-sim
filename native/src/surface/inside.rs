// A big hull's volumes from close by, inside the boxes fitted to its convex hulls: a box may stand a hundred meters off the skin, and a hull
// that turns puts a ship in one without touching it.
use super::*;

// The face planes of `s`'s volume number `k`, when it was fitted to a convex hull.
pub(super) fn planes_of(s: &Surface, k: usize) -> Option<&[[f64; 4]]> {
    s.hulls.get(k).map(Vec::as_slice).filter(|planes| !planes.is_empty())
}

// `nearest_on` for volume number `k` of `s`, and inside its box on the convex hull the box was fitted to, whose skin may be a hundred
// meters farther in: a ship that the hull's turn has put there is beside the hull, not in it. 0 only in the solid itself.
pub(super) fn nearest_solid(s: &Surface, k: usize, q: V) -> (f64, V) {
    let (d, near) = nearest_on(&s.volumes[k], q);
    match planes_of(s, k) {
        Some(planes) if d == 0.0 => {
            let near = nearest_in_hull(planes, farthest_face(planes, q).0, q);
            (len3(sub3(near, q)), near)
        }
        _ => (d, near),
    }
}

// The face of `planes` that `q` is farthest out of (or least deep behind), and how far.
pub(super) fn farthest_face(planes: &[[f64; 4]], q: V) -> (usize, f64) {
    planes
        .iter()
        .map(|n| dot3([n[0], n[1], n[2]], q) - n[3])
        .enumerate()
        .fold((0, f64::NEG_INFINITY), |a, b| if b.1 > a.1 { b } else { a })
}

// How far the point given to a ship in the solid lies from it, m.
pub(super) const INSIDE_M: f64 = 0.2;

// The unit way from `q` that leads out of every volume of `s` by the shortest line, square to a face of one it is in; none outside them.
pub(super) fn way_out_of_solid(s: &Surface, q: V) -> Option<V> {
    let holds = |k: usize, at: V| len3(sub3(at, s.volumes[k].centre)) <= s.volumes[k].reach && nearest_solid(s, k, at).0 == 0.0;
    let mut best: Option<(f64, V)> = None;
    for k in (0..s.volumes.len()).filter(|&k| holds(k, q)) {
        for dir in faces(s, k, q) {
            // Through one volume after another until it is in none.
            let (mut far, mut at) = (0.0, q);
            while best.is_none_or(|(least, _)| far < least)
                && let Some(next) = (0..s.volumes.len()).find(|&n| holds(n, at))
            {
                far += depth_along(s, next, at, dir) + INSIDE_M;
                at = add3(q, scale3(dir, far));
            }
            if best.is_none_or(|(least, _)| far < least) {
                best = Some((far, dir));
            }
        }
    }
    best.map(|(_, dir)| dir)
}

// The outward normals of volume number `k` (body frame): its hull's faces, its box's, or the one way off a capsule's axis.
fn faces(s: &Surface, k: usize, q: V) -> Vec<V> {
    let v = &s.volumes[k];
    if let Some(planes) = planes_of(s, k) {
        return planes.iter().map(|n| [n[0], n[1], n[2]]).collect();
    }
    if v.capsule {
        let l = local(v, q);
        let off = [l[0], 0.0, l[2]];
        let side = if len3(off) > 1e-6 { unit3(off) } else { [1.0, 0.0, 0.0] };
        return vec![sub3(to_body(v, side), v.centre)];
    }
    v.axes.iter().flat_map(|&a| [a, scale3(a, -1.0)]).collect()
}

// How far it is from `at` in volume number `k` to its skin along the unit way `dir`.
fn depth_along(s: &Surface, k: usize, at: V, dir: V) -> f64 {
    let v = &s.volumes[k];
    if let Some(planes) = planes_of(s, k) {
        let through = |n: &[f64; 4]| {
            let along = dot3([n[0], n[1], n[2]], dir);
            (along > 1e-9).then(|| (n[3] - dot3([n[0], n[1], n[2]], at)) / along)
        };
        return planes.iter().filter_map(through).fold(f64::INFINITY, f64::min).clamp(0.0, 2.0 * v.reach);
    }
    // From outside back in: where the line from beyond the volume enters it.
    let (near, far) = (local(v, at), local(v, add3(at, scale3(dir, 2.0 * v.reach))));
    let t = if v.capsule { capsule_entry(far, near, v.half[0], v.half[1]) } else { box_entry(far, near, v.half) };
    2.0 * v.reach * (1.0 - t.unwrap_or(1.0))
}

// `volume_entry` from within the grown box, on the convex hull `planes` it was fitted to.
pub(super) fn hull_face_entry(v: &SurfaceVolume, planes: &[[f64; 4]], a: V, d: V, inflate: f64) -> Option<(f64, V)> {
    let t = grown_hull_entry(v, planes, a, add3(a, d), inflate).filter(|&t| t > 0.0)?;
    let n = planes[farthest_face(planes, add3(a, scale3(d, t))).0];
    Some((t, [n[0], n[1], n[2]]))
}
