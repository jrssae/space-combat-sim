// A fighter's run on a hull whose own parts stand between it and the mount it aims at: it still comes in, and from afar it closes on
// the hull while it goes round.
use super::*;
use crate::v3::length;

// The station as boxes `(centre, half extents)`, seen from `at`, its one mount at `mount`.
fn bench_at(boxes: &[([f64; 3], [f64; 3])], mount: Vector3, at: Vector3) -> Bench {
    let mut packed = Vec::new();
    for (c, h) in boxes {
        packed.extend([0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, c[0], c[1], c[2], h[0], h[1], h[2]]);
    }
    let mut rows = rows_with(&[(RAIDER, 1, at)], 500.0, 0.0);
    rows.surfaces = Some(Arc::new(HashMap::from([(STATION, Arc::new(surface::from_packed(&packed, 0.0)))])));
    let mut bench = Bench::new(rows);
    bench.field.sub_points = vec![SubPoint { row: 0, slot: 0, local: mount, target: 0 }];
    bench
}

// Flies the raider by the velocity it wishes for `seconds`: how far from `mount` it was each second.
fn fly(bench: &mut Bench, mount: Vector3, seconds: usize) -> Vec<f64> {
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    let mut gaps = Vec::new();
    let points = bench.field.sub_points.clone();
    for tick in 0..seconds * 10 {
        let now_s = 10.0 + 0.1 * tick as f64;
        bench.think(&mut brain, now_s, STATION, now_s - 0.5, 12);
        let v = brain.desired_velocity;
        bench.rows.velocities[1] = v;
        let at = bench.rows.positions[1] + v * 0.1;
        move_row(bench, 1, at);
        bench.field.sub_points = points.clone();
        if tick % 10 == 9 {
            gaps.push(f64::from(length(at - mount)));
        }
    }
    gaps
}

#[test]
fn a_hulls_own_part_just_before_the_mount_does_not_hold_a_run_off() {
    // A plate 100 m over the mount hides it from above; the run breaks off long before the plate.
    let mount = Vector3::new(0.0, 52.0, 0.0);
    let hull = [([0.0, 0.0, 0.0], [50.0, 50.0, 500.0]), ([0.0, 150.0, 0.0], [120.0, 5.0, 120.0])];
    let mut bench = bench_at(&hull, mount, Vector3::new(30.0, 3000.0, 0.0));
    let gaps = fly(&mut bench, mount, 40);
    let nearest = gaps.iter().copied().fold(f64::INFINITY, f64::min);
    assert!(nearest < 900.0, "it comes in to fire: {gaps:?}");
}

#[test]
fn a_run_on_the_far_side_of_a_hull_closes_in_while_it_goes_round() {
    // The mount under a hull 800 m across, the raider 4 km over it.
    let mount = Vector3::new(0.0, -402.0, 0.0);
    let hull = [([0.0, 0.0, 0.0], [400.0, 400.0, 1500.0])];
    let start = Vector3::new(30.0, 4000.0, 0.0);
    let mut bench = bench_at(&hull, mount, start);
    let gaps = fly(&mut bench, mount, 90);
    let farthest = gaps.iter().copied().fold(0.0, f64::max);
    assert!(farthest < f64::from(length(start - mount)) + 50.0, "never farther out than it began: {gaps:?}");
    let nearest = gaps.iter().copied().fold(f64::INFINITY, f64::min);
    assert!(nearest < 900.0, "it comes round to the mount: {gaps:?}");
}

#[test]
fn a_station_with_one_part_in_sight_is_seen_whole() {
    // The drum's middle is 6.7 km from the raider and its skin over 2 km, the station's own row 3 km.
    let drum = 500;
    let mut rows = rows_with(&[(RAIDER, 1, Vector3::new(0.0, 3000.0, 0.0)), (drum, 0, Vector3::new(0.0, 0.0, 6000.0))], 50.0, 0.0);
    rows.rigid[2] = false;
    let mut skin = hull(100.0, 0.1);
    skin.named_by = STATION;
    Arc::make_mut(rows.surfaces.as_mut().unwrap()).insert(drum, Arc::new(skin));
    rows.roles[2] = ROLE_SURFACE;
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    let mut bench = Bench::new(rows);
    bench.think(&mut brain, 10.0, 0, NEVER, 12);
    assert_eq!(brain.contacts_seen, 1, "two hulls that have nothing to do with each other");
    bench.rows.mark_carried(|body| (body == STATION).then_some(0));
    bench.think(&mut brain, 10.1, 0, NEVER, 12);
    assert_eq!(brain.contacts_seen, 2, "one hull of two parts");
}
