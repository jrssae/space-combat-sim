// Points that surely lie inside a hull, for guns to aim at: the middle of each of its volumes, and the nearest solid spot to a
// place on or off its skin (a nozzle, a turret's base). A volume fitted to a convex hull is that hull, not the box round it,
// whose middle can be open space. Worked out once per hull, when its ship joins. Engine-free (test_sim_core reads this file).
use crate::rows::{Surface, SurfaceVolume};
use crate::surface::{add_hulls, dot3, from_packed, sub3};

type V = [f64; 3];

/// A spot nearest a place lies this deep inside the volume it is on, m, or half as deep as the volume's middle in a thin one.
const DEPTH_M: f64 = 1.0;
/// Halvings of the way from a place to a volume's middle: under a millimetre on the longest hull.
const HALVINGS: u32 = 24;

fn between(a: V, b: V, t: f64) -> V {
    [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t]
}

/// How deep body-frame point `q` lies under the skin of volume `k` of `s`, m; negative outside it.
pub fn depth(s: &Surface, k: usize, q: V) -> f64 {
    if let Some(planes) = s.hulls.get(k).filter(|p| !p.is_empty()) {
        return planes.iter().map(|p| p[3] - dot3([p[0], p[1], p[2]], q)).fold(f64::INFINITY, f64::min);
    }
    let v: &SurfaceVolume = &s.volumes[k];
    let d = sub3(q, v.centre);
    let l = [dot3(d, v.axes[0]), dot3(d, v.axes[1]), dot3(d, v.axes[2])];
    if v.capsule {
        let off = [l[0], l[1] - l[1].clamp(-v.half[0], v.half[0]), l[2]];
        return v.half[1] - dot3(off, off).sqrt();
    }
    (0..3).map(|i| v.half[i] - l[i].abs()).fold(f64::INFINITY, f64::min)
}

/// The solid points of a hull of `volumes` and `hulls` (`surface::from_packed`, `add_hulls`): a point inside each volume, in
/// order, then the solid spot nearest each of `places`. Nothing for a hull without volumes.
pub fn points(volumes: &[f64], hulls: &[f64], places: &[V]) -> Vec<V> {
    let mut s = from_packed(volumes, 0.0);
    add_hulls(&mut s, hulls);
    let corners = corner_means(hulls, s.volumes.len());
    let middles: Vec<V> = (0..s.volumes.len()).map(|k| middle(&s, k, corners[k])).collect();
    if middles.is_empty() {
        return middles;
    }
    let spots: Vec<V> = places.iter().map(|&q| nearest(&s, &middles, q)).collect();
    [middles, spots].concat()
}

// The middle of volume `k`: its box's while that is well inside it, else the mean of its hull's corners, which always is.
fn middle(s: &Surface, k: usize, corners: Option<V>) -> V {
    let centre = s.volumes[k].centre;
    match corners {
        Some(mean) if depth(s, k, centre) < DEPTH_M && depth(s, k, mean) > depth(s, k, centre) => mean,
        _ => centre,
    }
}

// The solid spot nearest `q`: on the way to the middle of each volume, where it is deep enough; `q` itself when it is already.
fn nearest(s: &Surface, middles: &[V], q: V) -> V {
    let mut best = (f64::INFINITY, q);
    for (k, &m) in middles.iter().enumerate() {
        let wanted = DEPTH_M.min(0.5 * depth(s, k, m));
        let at = if depth(s, k, q) >= wanted {
            q
        } else {
            // A volume is convex, so past the first spot deep enough every other is too.
            let (mut out, mut inside) = (0.0, 1.0);
            for _ in 0..HALVINGS {
                let t = 0.5 * (out + inside);
                if depth(s, k, between(q, m, t)) >= wanted { inside = t } else { out = t }
            }
            between(q, m, inside)
        };
        let way = sub3(at, q);
        let d = dot3(way, way);
        if d < best.0 {
            best = (d, at);
        }
    }
    best.1
}

// The mean of each volume's hull corners (`flat` as `add_hulls` reads it), none for a volume without a hull.
fn corner_means(flat: &[f64], volumes: usize) -> Vec<Option<V>> {
    let mut out = vec![None; volumes];
    let mut at = 0;
    while at + 2 <= flat.len() && flat[at + 1] >= 0.0 {
        let (k, n) = (flat[at] as usize, flat[at + 1] as usize);
        let Some(points) = flat.get(at + 2..at + 2 + n * 3) else {
            break;
        };
        at += 2 + n * 3;
        if k < volumes && n >= 4 {
            let sum = points.chunks_exact(3).fold([0.0; 3], |s, p| [s[0] + p[0], s[1] + p[1], s[2] + p[2]]);
            out[k] = Some(sum.map(|x| x / n as f64));
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    const IDENTITY: [f64; 10] = [0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0];

    fn block(centre: V, half: V) -> Vec<f64> {
        [&IDENTITY[..], &centre, &half].concat()
    }

    fn deepest(volumes: &[f64], hulls: &[f64], q: V) -> f64 {
        let mut s = from_packed(volumes, 0.0);
        add_hulls(&mut s, hulls);
        (0..s.volumes.len()).map(|k| depth(&s, k, q)).fold(f64::NEG_INFINITY, f64::max)
    }

    #[test]
    fn a_block_solid_in_the_middle_keeps_its_middle() {
        assert_eq!(points(&block([1.0, 2.0, 3.0], [5.0; 3]), &[], &[]), vec![[1.0, 2.0, 3.0]]);
    }

    #[test]
    fn a_hull_that_leaves_its_boxs_middle_open_gives_a_point_inside_it() {
        // A thin wedge along two edges of its box: the box's middle is outside.
        let corners: [V; 6] = [[-10.0, -10.0, -5.0], [10.0, -10.0, -5.0], [-10.0, -6.0, -5.0], [-10.0, -10.0, 5.0], [10.0, -10.0, 5.0], [-10.0, -6.0, 5.0]];
        let (volumes, hull) = (block([0.0, 0.0, 0.0], [10.0, 10.0, 5.0]), [&[0.0, 6.0][..], &corners.concat()].concat());
        assert!(deepest(&volumes, &hull, [0.0; 3]) < 0.0);
        let found = points(&volumes, &hull, &[]);
        assert!(deepest(&volumes, &hull, found[0]) > 0.5, "{found:?}");
    }

    #[test]
    fn a_place_off_the_skin_gives_the_nearest_spot_under_it() {
        let volumes = [block([0.0, 0.0, 0.0], [5.0, 5.0, 50.0]), block([40.0, 0.0, 0.0], [0.6, 5.0, 5.0])].concat();
        let found = points(&volumes, &[], &[[0.0, 0.0, 60.0], [0.0, 1.0, 2.0], [38.0, 0.0, 0.0]]);
        assert!((found[2][2] - 49.0).abs() < 1e-3, "a meter in from the stern: {:?}", found[2]);
        assert_eq!(found[3], [0.0, 1.0, 2.0], "deep inside already");
        assert!((deepest(&volumes, &[], found[4]) - 0.3).abs() < 1e-3, "half way into a thin plate: {:?}", found[4]);
        assert!(found[4][0] > 39.0, "the nearer volume");
    }

    #[test]
    fn a_hull_without_volumes_has_none() {
        assert!(points(&[], &[], &[[1.0, 2.0, 3.0]]).is_empty());
    }
}
