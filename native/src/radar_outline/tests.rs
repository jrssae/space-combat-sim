// The station's outline on the radar: how far its near edge lies, how it turns and grows, and the triangles drawn from it.
use super::*;
use crate::surface::from_packed;

const HALF: V = [1500.0, 1500.0, 10_000.0];

// A box of `half` round `centre`, along its body's axes.
fn a_box(centre: V, half: V) -> Vec<f64> {
    [vec![0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0], centre.to_vec(), half.to_vec()].concat()
}

fn long_hull() -> Vec<Block> {
    blocks(&from_packed(&a_box([0.0; 3], HALF), 0.0))
}

// The outline of the long hull with its middle at `origin` and its length along the columns of `basis`, from a ship at the origin.
fn seen(basis: &Basis, origin: Vector3) -> Outline {
    let mut out = Outline::default();
    add_outline(&long_hull(), basis, origin, Vector3::ZERO, &Basis::IDENTITY, &mut out);
    out
}

// How far off, on the radar's own scale, a thing level with the ship is that the display puts at `p`: `to_unit` the other way.
fn level(p: Vector2) -> f32 {
    use crate::radar_kernel::{PERSPECTIVE, TILT_RAD};
    let (a, c) = ((PERSPECTIVE * TILT_RAD.sin()) as f32, TILT_RAD.cos() as f32);
    let y = (1.0 - (1.0 + 4.0 * a * p.y / c).sqrt()) / (2.0 * a);
    Vector2::new(p.x / (1.0 - a * y), y).length()
}

// How far off the outline's nearest edge is, on the radar's scale.
fn near_edge(o: &Outline) -> f32 {
    let mut best = f32::INFINITY;
    for poly in polygons(o) {
        for i in 0..poly.len() {
            let (a, b) = (poly[i], poly[(i + 1) % poly.len()]);
            best = (0..=40).map(|k| level(a + (b - a) * (k as f32 / 40.0))).fold(best, f32::min);
        }
    }
    best
}

fn span(o: &Outline) -> Vector2 {
    let (mut lo, mut hi) = (Vector2::new(9.0, 9.0), Vector2::new(-9.0, -9.0));
    for p in &o.points {
        lo = Vector2::new(lo.x.min(p.x), lo.y.min(p.y));
        hi = Vector2::new(hi.x.max(p.x), hi.y.max(p.y));
    }
    hi - lo
}

#[test]
fn the_near_edge_is_as_far_off_as_the_hull() {
    // Its length along the ship's own line, and across it.
    let across = Basis::from_cols(Vector3::new(0.0, 0.0, -1.0), Vector3::new(0.0, 1.0, 0.0), Vector3::new(1.0, 0.0, 0.0));
    let (right, ahead) = (Vector3::new(1.0, 0.0, 0.0), Vector3::new(0.0, 0.0, -1.0));
    for gap in [20_000.0_f64, 10_000.0, 5000.0, 2000.0, 500.0] {
        let wanted = radius_for_range(gap) as f32;
        let seen_from = [("its side, abeam", &Basis::IDENTITY, right, HALF[0]), ("its end, abeam", &across, right, HALF[2]),
            ("its side, ahead", &across, ahead, HALF[0]), ("its end, ahead", &Basis::IDENTITY, ahead, HALF[2])];
        for (what, basis, way, half) in seen_from {
            let whole = seen(basis, way * (gap + half) as f32);
            let cleared = clear(whole.clone(), wanted);
            assert!((near_edge(&cleared) - wanted).abs() < 0.01, "{what} at {gap}: {} against {wanted}", near_edge(&cleared));
            let (all, left) = (span(&whole), span(&cleared));
            assert!(left.x > 0.85 * all.x, "{what} at {gap}: about as wide as before, {left:?} of {all:?}");
        }
    }
}

#[test]
fn nothing_is_drawn_nearer_than_the_hull_is_even_right_above_it() {
    // A hull all round overhead, 700 m up: the display puts it across the center.
    let mut over = Outline::default();
    add_outline(&long_hull(), &Basis::IDENTITY, Vector3::new(0.0, 2200.0, 0.0), Vector3::ZERO, &Basis::IDENTITY, &mut over);
    assert!(contains(&over, Vector2::ZERO));
    let free = radius_for_range(700.0) as f32;
    let cleared = clear(over.clone(), free);
    assert!((near_edge(&cleared) - free).abs() < 0.02 * free, "{} {free}", near_edge(&cleared));
    // Everything farther out is as it was.
    for k in 0..400 {
        let p = Vector2::from_angle(0.7 * k as f32) * (0.002 * k as f32);
        if (level(p) - free).abs() > 0.01 * free {
            assert_eq!(contains(&cleared, p), level(p) > free && contains(&over, p), "{p:?}");
        }
    }
    let off = seen(&Basis::IDENTITY, Vector3::new(8000.0, 0.0, 0.0));
    assert_eq!(clear(off.clone(), free).points, off.points, "a hull off to the side stays whole");
}

fn contains(o: &Outline, p: Vector2) -> bool {
    polygons(o).iter().any(|poly| (0..poly.len()).all(|i| (poly[(i + 1) % poly.len()] - poly[i]).cross(p - poly[i]) >= 0.0))
}

fn polygons(o: &Outline) -> Vec<Vec<Vector2>> {
    let mut from = 0;
    o.counts.iter().map(|&n| { from += n as usize; o.points[from - n as usize..from].to_vec() }).collect()
}

#[test]
fn it_lies_as_the_hull_lies_and_grows_as_it_nears() {
    let ahead = Vector3::new(0.0, 0.0, -12_000.0);
    let across = Basis::from_cols(Vector3::new(0.0, 0.0, -1.0), Vector3::new(0.0, 1.0, 0.0), Vector3::new(1.0, 0.0, 0.0));
    let (end_on, broadside) = (span(&seen(&Basis::IDENTITY, ahead)), span(&seen(&across, ahead)));
    assert!(end_on.y > 1.2 * end_on.x, "its length runs away from us: {end_on:?}");
    assert!(broadside.x > 2.0 * broadside.y, "its length runs across: {broadside:?}");
    let widths: Vec<f32> = [24_000.0_f32, 12_000.0, 6000.0, 2500.0].iter().map(|&r| span(&seen(&across, Vector3::new(0.0, 0.0, -r))).x).collect();
    assert!(widths.windows(2).all(|w| w[1] > w[0]), "wider the nearer: {widths:?}");
    // The ship's own turn turns it: nose to the right, what lay ahead lies to the left.
    let mut out = Outline::default();
    let right = Basis::from_cols(Vector3::new(0.0, 0.0, 1.0), Vector3::new(0.0, 1.0, 0.0), Vector3::new(-1.0, 0.0, 0.0));
    add_outline(&long_hull(), &across, ahead, Vector3::ZERO, &right, &mut out);
    assert!(out.points.iter().all(|p| p.x < 0.0), "to the left");
    assert!(span(&out).y > 2.0 * span(&out).x, "and it stands");
}

#[test]
fn small_and_buried_volumes_are_left_out() {
    let packed = [a_box([0.0; 3], HALF), a_box([0.0, 0.0, 500.0], [200.0; 3]), a_box([1510.0, 0.0, 0.0], [20.0; 3]), a_box([3000.0, 0.0, 0.0], [300.0; 3]),
        a_box([3000.0, 0.0, 0.0], [300.0; 3])].concat();
    let kept = blocks(&from_packed(&packed, 0.0));
    assert_eq!(kept.iter().map(|b| b.centre[0]).collect::<Vec<f64>>(), [0.0, 3000.0]);
}

#[test]
fn the_triangles_cover_each_polygon_and_grow_past_its_edge() {
    let square = [Vector2::new(0.0, 0.0), Vector2::new(0.1, 0.0), Vector2::new(0.1, 0.1), Vector2::new(0.0, 0.1)];
    let points = [&square[..], &square[..3]].concat();
    let centre = Vector2::new(50.0, 60.0);
    let (plain, indices) = triangles(&points, &[4, 3], centre, 100.0, 0.0);
    assert_eq!((plain.len(), indices.len()), (7, 9));
    assert_eq!(plain[2], Vector2::new(60.0, 70.0));
    assert_eq!(indices[6..], [4, 5, 6]);
    let (grown, _) = triangles(&points, &[4, 3], centre, 100.0, 2.0);
    assert!((grown[0] - Vector2::new(48.0, 58.0)).length() < 1e-4 && (grown[2] - Vector2::new(62.0, 72.0)).length() < 1e-4, "{grown:?}");
}

#[test]
fn a_small_station_keeps_its_shape_and_a_busy_one_only_its_longest_blocks() {
    // 800 m long: 90 m pieces count, 60 m ones are under a tenth of it. On a long station both are left out.
    let small = [a_box([0.0; 3], [100.0, 100.0, 400.0]), a_box([300.0, 0.0, 0.0], [45.0; 3]), a_box([0.0, 300.0, 0.0], [30.0; 3])].concat();
    assert_eq!(blocks(&from_packed(&small, 0.0)).len(), 2);
    let long = [a_box([0.0; 3], HALF), a_box([3000.0, 0.0, 0.0], [45.0; 3])].concat();
    assert_eq!(blocks(&from_packed(&long, 0.0)).len(), 1);
    let busy: Vec<f64> = (0..400).flat_map(|i| a_box([400.0 * f64::from(i), 0.0, 0.0], [100.0 + f64::from(i % 200), 100.0, 100.0])).collect();
    let kept = blocks(&from_packed(&busy, 0.0));
    assert_eq!(kept.len(), MOST_BLOCKS);
    assert!(kept.iter().all(|b| b.half[0] >= 150.0), "the longest ones stay");
    assert!(blocks(&from_packed(&[], 0.0)).is_empty());
}
