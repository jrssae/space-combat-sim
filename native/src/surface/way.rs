// A big hull's surface as a pilot's way sees it (`kernels::round`): where a straight way meets it, and the corners a way round clears.
use super::*;

/// The share of the room a ship has to a skin that its way may still use up without meeting it.
pub const NEARER: f64 = 0.8;

/// Where along the World way from `a` to `b` (0..1) it first comes within `room` m of one of row `j`'s volumes, or none. From a place
/// nearer to the skin than that already it is met once the way comes nearer still, so a way off a skin or along it is free. A turning hull
/// is met where its parts sweep, however they stand now.
pub fn meets(rows: &Rows, j: usize, a: Vector3, b: Vector3, room: f64) -> Option<f64> {
    let s = rows.surface(j)?;
    let (basis, origin) = (&rows.bases[j], rows.positions[j]);
    let (near, b) = (a, into_body(basis, origin, b));
    let a = into_body(basis, origin, a);
    if segment_point_distance(a, b, [0.0; 3]) > s.reach + room {
        return None;
    }
    let room = NEARER * gap_to(rows, j, near, s.sweeps(), room / NEARER);
    let entries = s.volumes.iter().enumerate().filter_map(|(k, v)| volume_meets(s, k, v, a, b, room));
    entries.fold(None, |best: Option<f64>, t| Some(best.map_or(t, |b| b.min(t))))
}

/// Whether the World way from `a` to `b` comes within `room` m of row `j`'s volume `k`, from farther off than that.
pub fn meets_volume(rows: &Rows, j: usize, k: usize, a: Vector3, b: Vector3, room: f64) -> bool {
    let (basis, origin) = (&rows.bases[j], rows.positions[j]);
    rows.surface(j).is_some_and(|s| volume_meets(s, k, &s.volumes[k], into_body(basis, origin, a), into_body(basis, origin, b), room).is_some())
}

// Where the body-frame way from `a` to `b` first comes within `room` m of volume `v`, the `k`th. None from inside of that: no way tells
// it how to get out.
fn volume_meets(s: &Surface, k: usize, v: &SurfaceVolume, a: V, b: V, room: f64) -> Option<f64> {
    if s.sweeps() {
        return ring_entry(v.swept, a, sub3(b, a), room).map(|(t, _)| t);
    }
    if segment_point_distance(a, b, v.centre) > v.reach + room * 1.8 {
        return None;
    }
    let t = match s.hulls.get(k).filter(|p| !p.is_empty()) {
        Some(planes) => grown_hull_entry(v, planes, a, b, room),
        None if v.capsule => capsule_entry(local(v, a), local(v, b), v.half[0], v.half[1] + room),
        None => box_entry(local(v, a), local(v, b), v.half.map(|h| h + room)),
    };
    t.filter(|&t| t > 0.0)
}

/// The corners of each volume of row `j` as seen from World point `from` along the three unit vectors `axes`: which volume it is, the points
/// that span it, and how far it reaches round each of them. One that turns is spanned by the ring it sweeps.
pub fn outline(rows: &Rows, j: usize, from: Vector3, axes: [Vector3; 3], mut each: impl FnMut(usize, &[V], f64)) {
    let Some(s) = rows.surface(j) else {
        return;
    };
    let (basis, origin) = (&rows.bases[j], rows.positions[j]);
    // The axes seen in the body's frame, so that a point takes three products.
    let axes = axes.map(|a| into_body(basis, Vector3::ZERO, a));
    let at = into_body(basis, origin, from);
    let seen = |p: V| axes.map(|a| dot3(p, a));
    if s.sweeps() {
        const ROUND: usize = 8;
        let step = std::f64::consts::TAU / ROUND as f64;
        for (n, v) in s.volumes.iter().enumerate() {
            let r = v.swept[1] / libm::cos(0.5 * step);
            let corners: [V; 2 * ROUND] = std::array::from_fn(|k| {
                let (sin, cos) = libm::sincos(step * (k / 2) as f64);
                seen(sub3([r * cos, r * sin, v.swept[2 + k % 2]], at))
            });
            each(n, &corners, 0.0);
        }
        return;
    }
    for (n, v) in s.volumes.iter().enumerate() {
        let middle = seen(sub3(v.centre, at));
        if v.capsule {
            let up = seen(scale3(v.axes[1], v.half[0]));
            each(n, &[sub3(middle, up), add3(middle, up)], v.half[1]);
            continue;
        }
        let sides: [V; 3] = std::array::from_fn(|k| seen(scale3(v.axes[k], v.half[k])));
        let corners: [V; 8] = std::array::from_fn(|k| {
            (0..3).fold(middle, |p, i| if k & (1 << i) == 0 { sub3(p, sides[i]) } else { add3(p, sides[i]) })
        });
        each(n, &corners, 0.0);
    }
}

/// Whether the World segment from `a` to `b` enters row `j`'s surface grown by `inflate`; false without a surface.
pub fn segment_enters(rows: &Rows, j: usize, a: Vector3, b: Vector3, inflate: f64) -> bool {
    let Some(s) = rows.surface(j) else {
        return false;
    };
    let (basis, origin) = (&rows.bases[j], rows.positions[j]);
    sweep(
        s,
        into_body(basis, origin, a),
        into_body(basis, origin, b),
        inflate,
    )
    .is_some()
}
