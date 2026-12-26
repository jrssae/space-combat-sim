// The swept ram test's unit tests (M10-T68): the engine's box rules, GJK on simple cases, and the hull's tree, which must
// never skip a volume the exact tests would let on, so a pair's answer is the one a pass over every volume gives.
use super::*;

const ID: Basis = Basis::IDENTITY;
const DT: f32 = 1.0 / 60.0;

// A seeded stream of numbers in [lo, hi).
struct Seeded(u64);

impl Seeded {
    fn next(&mut self, lo: f32, hi: f32) -> f32 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        lo + (hi - lo) * ((self.0 >> 40) as f32 / (1u64 << 24) as f32)
    }
}

fn turn(yaw: f32, pitch: f32) -> Basis {
    let (sy, cy, sp, cp) = (yaw.sin(), yaw.cos(), pitch.sin(), pitch.cos());
    let about_y = Basis { rows: [Vector3::new(cy, 0.0, sy), Vector3::new(0.0, 1.0, 0.0), Vector3::new(-sy, 0.0, cy)] };
    let about_x = Basis { rows: [Vector3::new(1.0, 0.0, 0.0), Vector3::new(0.0, cp, -sp), Vector3::new(0.0, sp, cp)] };
    basis_mul(&about_y, &about_x)
}

// A box volume, and its core shrunk by `shrink`, as `Convex.of` places them in the body frame.
fn boxed(centre: Vector3, axes: Basis, half: Vector3, shrink: f32) -> (Convex, Convex) {
    let make = |half: Vector3| {
        let empty = half.x < 0.0 || half.y < 0.0 || half.z < 0.0;
        let c = Convex {
            is_box: true,
            empty,
            centre,
            axes,
            half,
            p0: Vector3::ZERO,
            p1: Vector3::ZERO,
            radius: 0.0,
            reach: f64::from(length(half)),
            bounds: Box3 { position: Vector3::ZERO, size: Vector3::ZERO },
        };
        c.placed(&ID, Vector3::ZERO)
    };
    (make(half), make(sub(half, Vector3::new(shrink, shrink, shrink))))
}

// A capsule volume along `axis` (unit) and its core.
fn capsule(centre: Vector3, axis: Vector3, half_segment: f32, radius: f64, shrink: f64) -> (Convex, Convex) {
    let make = |radius: f64| {
        let c = Convex {
            is_box: false,
            empty: radius < 0.0,
            centre,
            axes: ID,
            half: Vector3::ZERO,
            p0: sub(centre, scale(axis, half_segment)),
            p1: add(centre, scale(axis, half_segment)),
            radius,
            reach: f64::from(half_segment) + radius,
            bounds: Box3 { position: Vector3::ZERO, size: Vector3::ZERO },
        };
        c.placed(&ID, Vector3::ZERO)
    };
    (make(radius), make(radius - shrink))
}

// A hull of `count` volumes spread over `span` metres along z, its box and radius as `Damageable` builds them.
fn hull(rng: &mut Seeded, count: usize, span: f32, size: f32) -> Hull {
    let mut volumes = Vec::new();
    let mut cores = Vec::new();
    for i in 0..count {
        let at = Vector3::new(rng.next(-span * 0.1, span * 0.1), rng.next(-span * 0.05, span * 0.05), rng.next(-span, span));
        let (v, c) = if i % 3 == 0 {
            let axis = xform(&turn(rng.next(-3.0, 3.0), rng.next(-1.0, 1.0)), Vector3::new(0.0, 1.0, 0.0));
            capsule(at, axis, rng.next(0.2, size), f64::from(rng.next(0.2, size * 0.5)), 0.3)
        } else {
            let half = Vector3::new(rng.next(0.2, size), rng.next(0.15, size * 0.5), rng.next(0.2, size * 2.0));
            boxed(at, turn(rng.next(-3.0, 3.0), rng.next(-0.5, 0.5)), half, 0.3)
        };
        volumes.push(v);
        cores.push(c);
    }
    let mut bounds = volumes[0].bounds;
    let mut radius: f64 = 0.0;
    for v in &volumes {
        bounds = bounds.merge(&v.bounds);
        radius = radius.max(f64::from(length(v.centre)) + v.reach);
    }
    Hull::new(radius, bounds, volumes, cores)
}

#[test]
fn boxes_merge_and_meet_as_the_engine_does() {
    let unit = Box3 { position: Vector3::ZERO, size: Vector3::new(1.0, 1.0, 1.0) };
    let beside = Box3 { position: Vector3::new(1.0, 0.0, 0.0), size: Vector3::new(1.0, 1.0, 1.0) };
    assert!(!unit.intersects(&beside), "touching faces do not intersect");
    assert!(!beside.intersects(&unit));
    let point = Box3 { position: Vector3::new(0.5, 0.5, 0.5), size: Vector3::ZERO };
    assert!(point.intersects(&unit), "a point inside does");
    // `AABB(0.1, 0.2, 0.3, 1, 1, 1).merge(AABB(-0.1, 0.7, 0.3, 0.3, 2, 1))` in the engine.
    let a = Box3 { position: Vector3::new(0.1, 0.2, 0.3), size: Vector3::new(1.0, 1.0, 1.0) };
    let b = Box3 { position: Vector3::new(-0.1, 0.7, 0.3), size: Vector3::new(0.3, 2.0, 1.0) };
    let m = a.merge(&b);
    assert_eq!(m.position, Vector3::new(-0.1, 0.2, 0.3));
    assert_eq!(m.size, Vector3::new(1.2, 2.5, 0.99999994));
}

#[test]
fn gjk_meets_boxes_and_capsules() {
    let (plate, _) = boxed(Vector3::ZERO, ID, Vector3::new(2.0, 0.3, 2.0), 0.0);
    let (near, _) = boxed(Vector3::new(1.9, 0.0, 0.0) * 2.0, ID, Vector3::new(2.0, 2.0, 2.0), 0.0);
    let (far, _) = boxed(Vector3::new(4.1, 0.0, 0.0), ID, Vector3::new(2.0, 2.0, 2.0), 0.0);
    assert!(overlaps(&near, Vector3::ZERO, &plate));
    assert!(!overlaps(&far, Vector3::ZERO, &plate));
    let (below, _) = boxed(Vector3::new(0.5, -6.0, 0.3), ID, Vector3::new(0.5, 0.5, 0.5), 0.0);
    assert!(!overlaps(&below, Vector3::ZERO, &plate), "apart at the start");
    assert!(overlaps(&below, Vector3::new(0.0, 12.0, 0.0), &plate), "12 m straight through a 0.6 m plate");
    let (pill, _) = capsule(Vector3::new(0.0, 0.6, -5.0), Vector3::new(1.0, 0.0, 0.0), 2.5, 0.5, 0.0);
    assert!(overlaps(&pill, Vector3::new(0.0, 0.0, 10.0), &plate), "a capsule swept across the plate's edge");
    let (high, _) = capsule(Vector3::new(0.0, 3.6, -5.0), Vector3::new(1.0, 0.0, 0.0), 2.5, 0.5, 0.0);
    assert!(!overlaps(&high, Vector3::new(0.0, 0.0, 10.0), &plate), "and one passing above it");
}

#[test]
fn bounding_spheres_say_when_two_volumes_can_first_be_near() {
    let (b, _) = boxed(Vector3::ZERO, ID, Vector3::new(1.0, 1.0, 1.0), 0.0);
    let half = Vector3::new(0.5, 0.5, 0.5);
    let (beside, _) = boxed(Vector3::new(10.0, 0.0, -5.0), ID, half, 0.0);
    assert_eq!(spheres_meet(&beside, Vector3::new(0.0, 0.0, 10.0), &b), -1.0);
    // Reaches sqrt(3) and sqrt(0.75): the spheres meet 2.598 m from b's centre, the faces only at 1.5 m.
    let (a, _) = boxed(Vector3::new(-5.0, 0.0, 0.0), ID, half, 0.0);
    let t = spheres_meet(&a, Vector3::new(10.0, 0.0, 0.0), &b);
    assert!((t - (5.0 - 3.0_f64.sqrt() - 0.75_f64.sqrt()) / 10.0).abs() < 1e-5, "{t}");
    assert!(!overlaps(&a, Vector3::new(10.0 * t as f32, 0.0, 0.0), &b), "never later than the volumes' own touch");
}

#[test]
fn the_tree_never_skips_a_volume_the_exact_tests_let_on() {
    let mut rng = Seeded(0x9e37_79b9_7f4a_7c15);
    let big = hull(&mut rng, 383, 500.0, 12.0);
    let (mut stack, mut found) = (Vec::new(), Vec::new());
    for q in 0..2000 {
        let at = Vector3::new(rng.next(-80.0, 80.0), rng.next(-40.0, 40.0), rng.next(-560.0, 560.0));
        let reach = rng.next(1.0, 30.0);
        let query = Box3 { position: at, size: Vector3::new(reach, reach * 0.5, reach * 2.0) };
        big.near_box(&query, &mut stack, &mut found);
        let all: Vec<u32> = (0..383).filter(|&j| query.intersects(&big.volumes[j as usize].bounds)).collect();
        assert!(all.iter().all(|j| found.binary_search(j).is_ok()), "box query {q} skipped a volume");
        assert!(found.windows(2).all(|w| w[0] < w[1]), "in index order");
        let rot = turn(rng.next(-3.0, 3.0), rng.next(-1.5, 1.5));
        let origin = Vector3::new(rng.next(-3000.0, 3000.0), rng.next(-300.0, 300.0), rng.next(-3000.0, 3000.0));
        let step = Vector3::new(rng.next(-20.0, 20.0), rng.next(-20.0, 20.0), rng.next(-20.0, 20.0));
        let target = Box3 { position: sub(origin, Vector3::new(reach, reach, reach)), size: Vector3::new(reach, reach, reach) };
        let target = Box3 { position: add(target.position, xform(&rot, at)), size: target.size };
        big.near_sphere(&rot, origin, step, &target, &mut stack, &mut found);
        let all: Vec<u32> = (0..383)
            .filter(|&i| {
                let v = &big.volumes[i as usize];
                sphere_reaches(transform(&rot, origin, v.centre), v.reach, step, &target)
            })
            .collect();
        assert!(all.iter().all(|i| found.binary_search(i).is_ok()), "sphere query {q} skipped a volume");
        assert!(found.windows(2).all(|w| w[0] < w[1]), "in index order");
    }
}

// `sweep_pair` as a pass over every volume, with no tree: the answer the tree must keep.
fn every_volume(mine: &Hull, at: &Pose, theirs: &Hull, their_at: &Pose, deep: bool) -> (Option<Vector3>, u64) {
    let to_second = transposed(&their_at.basis);
    let second_move = sub(their_at.end, their_at.start);
    let start = xform(&to_second, sub(at.start, their_at.start));
    let step = xform(&to_second, sub(sub(at.end, at.start), second_move));
    if segment_sphere(start, add(start, step), Vector3::ZERO, mine.radius + theirs.radius) < 0.0
        || !sphere_reaches(start, mine.radius, step, &theirs.bounds)
    {
        return (None, 0);
    }
    let rot = basis_mul(&to_second, &at.basis);
    let mut placed = 0;
    for (i, volume) in mine.volumes.iter().enumerate() {
        if !sphere_reaches(transform(&rot, start, volume.centre), volume.reach, step, &theirs.bounds) {
            continue;
        }
        placed += 1;
        let a = volume.placed(&rot, start);
        let swept = a.bounds.swept(step);
        if !swept.intersects(&theirs.bounds) {
            continue;
        }
        let core = mine.cores[i].placed(&rot, start);
        for (j, b) in theirs.volumes.iter().enumerate() {
            if !swept.intersects(&b.bounds) || !overlaps(&a, step, b) {
                continue;
            }
            if deep && !(overlaps(&a, step, &theirs.cores[j]) || overlaps(&core, step, b)) {
                continue;
            }
            let t = maxf(spheres_meet(&a, step, b), 0.0) as f32;
            let between = scale(add(add(a.centre, scale(step, t)), b.centre), 0.5);
            return (Some(add(add(their_at.start, scale(second_move, t)), xform(&their_at.basis, between))), placed);
        }
    }
    (None, placed)
}

#[test]
fn a_capital_and_its_fighters_ram_as_a_pass_over_every_volume() {
    let mut rng = Seeded(0x2545_f491_4f6c_dd1d);
    let capital = hull(&mut rng, 383, 500.0, 12.0);
    let mut scratch = Scratch::default();
    let (mut hits, mut sweeps) = (0, 0);
    for p in 0..600 {
        let fighter = hull(&mut rng, 13, 7.0, 2.0);
        let origin = Vector3::new(rng.next(-3000.0, 3000.0), rng.next(-300.0, 300.0), rng.next(-3000.0, 3000.0));
        // Somewhere inside the capital's box, so the early rejects pass and the volumes decide.
        let inside = Vector3::new(rng.next(-60.0, 60.0), rng.next(-30.0, 30.0), rng.next(-520.0, 520.0));
        let velocity = Vector3::new(rng.next(-1.0, 1.0), rng.next(-1.0, 1.0), rng.next(-1.0, 1.0));
        let velocity = scale(velocity, rng.next(0.0, 900.0));
        let small_basis = turn(rng.next(-3.0, 3.0), rng.next(-1.5, 1.5));
        let big_basis = turn(rng.next(-3.0, 3.0), rng.next(-0.3, 0.3));
        let small_start = add(origin, xform(&big_basis, inside));
        let small = Pose { basis: small_basis, start: small_start, end: add(small_start, scale(velocity, DT)) };
        let drift = Vector3::new(rng.next(-1.0, 1.0), 0.0, rng.next(-1.0, 1.0));
        let big = Pose { basis: big_basis, start: origin, end: add(origin, drift) };
        for (first, first_at, second, second_at) in [(&fighter, &small, &capital, &big), (&capital, &big, &fighter, &small)] {
            for deep in [true, false] {
                let swept = sweep_pair(first, first_at, second, second_at, deep, &mut scratch);
                let (point, placed) = every_volume(first, first_at, second, second_at, deep);
                assert_eq!(swept.point.map(|v| [v.x.to_bits(), v.y.to_bits(), v.z.to_bits()]),
                    point.map(|v| [v.x.to_bits(), v.y.to_bits(), v.z.to_bits()]), "pair {p}: the same point, bit for bit");
                assert_eq!(swept.placed, placed, "pair {p}: the same volumes placed");
                hits += usize::from(point.is_some());
                sweeps += 1;
            }
        }
    }
    assert!(hits > sweeps / 20, "enough hits to compare: {hits} of {sweeps}");
    assert!(hits < sweeps * 9 / 10, "and enough misses: {hits} of {sweeps}");
}

#[test]
fn a_flat_hull_needs_a_core_per_volume() {
    let bounds = Box3 { position: Vector3::ZERO, size: Vector3::new(1.0, 1.0, 1.0) };
    let one = [0.0; VOLUME_LEN];
    assert!(Hull::from_flat(1.0, bounds, &one, &one).is_some());
    assert!(Hull::from_flat(1.0, bounds, &one, &[]).is_none(), "no core");
    assert!(Hull::from_flat(1.0, bounds, &one[..VOLUME_LEN - 1], &one[..VOLUME_LEN - 1]).is_none(), "a short volume");
}
