// A long hull between rocks: which gap it takes, how fast, and when it stops (test builds only, outside the kernel's engine-free guard).
use super::*;
use crate::capital_brain::clear_shot::tests::{LONG, OURS, Sky, ship, v};

const AHEAD: Vector3 = Vector3::new(0.0, 0.0, -1.0);
const ZERO: Vector3 = Vector3::ZERO;

// An Omega's hull at the origin moving at `own`, with `rocks` round it, told to fly ahead at `mps`: what it does instead.
fn asked(own: Vector3, rocks: &[(Vector3, f64)], mps: f32) -> Option<(Vector3, Vector3)> {
    let spec = ship(1, true);
    let mut sky = Sky::new(&[(1, ZERO, OURS, LONG)], std::slice::from_ref(&spec));
    sky.rows.velocities[0] = own;
    for &(p, radius) in rocks {
        sky.rock(p, radius);
    }
    let near: Vec<i32> = (1..=rocks.len() as i32).collect();
    through(&spec.helm, &sky.rows, &near, 3600.0, 0, &Told { heading: AHEAD, wish: scale(AHEAD, mps), previous: None, to_go: f64::INFINITY }, 7)
}

// Rocks of 150 m that shut every way ahead of it, `off` m from its middle.
fn wall(off: f64) -> Vec<(Vector3, f64)> {
    let mut out = Vec::new();
    for i in -12..=12 {
        for j in -12..=12 {
            let d = normalized(v(i as f32 / 6.0, j as f32 / 6.0, -1.0));
            out.push((scale(d, off as f32), 150.0));
        }
    }
    out
}

#[test]
fn it_flies_bow_first_through_a_gap_too_narrow_for_its_sphere() {
    // Rocks 500 m to each side: its length does not fit, its girth does.
    let rocks = [(v(500.0, 0.0, -1500.0), 50.0), (v(-500.0, 0.0, -1500.0), 50.0)];
    let (bow, velocity) = asked(scale(AHEAD, 40.0), &rocks, 40.0).unwrap();
    assert!(dot(bow, AHEAD) > 0.999 && dot(velocity, AHEAD) > 39.0, "{bow:?} {velocity:?}");
}

#[test]
fn a_rock_ahead_slows_it_on_its_retros_to_what_they_can_stop() {
    let (bow, velocity) = asked(scale(AHEAD, 40.0), &wall(2200.0), 40.0).unwrap();
    assert!(dot(bow, AHEAD) > 0.99, "bow on, so that its retros brake it: {bow:?}");
    assert!(dot(velocity, AHEAD) < 39.0, "{velocity:?}");
}

#[test]
fn stopped_before_a_rock_it_turns_onto_a_gap_and_only_then_moves() {
    let rock = [(v(0.0, 0.0, -1500.0), 150.0)];
    let (bow, velocity) = asked(ZERO, &rock, 40.0).unwrap();
    assert!(dot(bow, AHEAD) < 0.99 && dot(bow, AHEAD) > 0.5, "the gap nearest its way: {bow:?}");
    assert!(length(velocity) < 0.1, "it turns on the spot: {velocity:?}");
}

#[test]
fn at_a_walk_it_lies_as_told_and_stops_short_of_a_rock_beside_it() {
    assert_eq!(asked(ZERO, &[(v(2500.0, 0.0, 0.0), 50.0)], 10.0), None, "with room it does as it is told");
    let (_, velocity) = asked(ZERO, &[(v(0.0, 0.0, -950.0), 50.0)], 10.0).unwrap();
    assert!(length(velocity) < 0.1, "{velocity:?}");
}

#[test]
fn told_to_back_off_it_backs_and_does_not_fly_on_ahead() {
    let spec = ship(1, true);
    let astern = scale(AHEAD, -30.0);
    for (z, held) in [(1700.0, false), (1000.0, true)] {
        let mut sky = Sky::new(&[(1, ZERO, OURS, LONG)], std::slice::from_ref(&spec));
        sky.rows.velocities[0] = scale(AHEAD, 25.0);
        sky.rock(v(0.0, 0.0, z), 50.0);
        let told = Told { heading: AHEAD, wish: astern, previous: Some(scale(AHEAD, 25.0)), to_go: f64::INFINITY };
        let (bow, velocity) = through(&spec.helm, &sky.rows, &[1], 3600.0, 0, &told, 7).unwrap_or((AHEAD, astern));
        assert_eq!(bow, AHEAD, "its bow stays on its enemy");
        assert!(velocity.z >= 0.0 && (velocity.z < 15.0) == held, "as far as the rock astern leaves it: {velocity:?}");
    }
}

#[test]
fn it_does_not_swing_its_bow_into_a_rock() {
    let spec = ship(1, true);
    let mut sky = Sky::new(&[(1, ZERO, OURS, LONG)], std::slice::from_ref(&spec));
    sky.rock(v(800.0, 0.0, -300.0), 60.0);
    let told = Told { heading: v(1.0, 0.0, 0.0), wish: ZERO, previous: None, to_go: f64::INFINITY };
    let (bow, _) = through(&spec.helm, &sky.rows, &[1], 3600.0, 0, &told, 7).unwrap();
    assert!(dot(bow, AHEAD) > 0.999, "{bow:?}");
    sky.rows.positions[1] = v(0.0, 800.0, -300.0);
    assert_eq!(through(&spec.helm, &sky.rows, &[1], 3600.0, 0, &told, 7), None, "a rock off its turn's plane is no matter");
}

#[test]
fn a_thin_hull_slides_out_from_between_rocks_beside_it() {
    // Rocks before and behind it, and beside its thin beam at its bow, middle and stern some within the round its height sweeps: it can
    // neither go on nor turn, and only a slide up or down is free.
    let spec = ship(1, true);
    let mut sky = Sky::new(&[(1, ZERO, OURS, [110.0, 281.0, 839.0])], std::slice::from_ref(&spec));
    let mut rocks = vec![(v(0.0, 0.0, -1100.0), 150.0), (v(0.0, 0.0, 1100.0), 150.0)];
    for (x, y) in [(200.0, 200.0), (-200.0, 200.0), (200.0, -200.0), (-200.0, -200.0)] {
        rocks.extend([-700.0, 0.0, 700.0].map(|z| (v(x, y, z), 30.0)));
        // Above and below its bow and its stern: some way up it can go, but not pitch.
        rocks.push((v(0.0, 2.4 * y, 3.5 * x), 60.0));
    }
    for &(p, radius) in &rocks {
        sky.rock(p, radius);
    }
    let near: Vec<i32> = (1..=rocks.len() as i32).collect();
    let told = Told { heading: AHEAD, wish: scale(AHEAD, 40.0), previous: None, to_go: f64::INFINITY };
    let (_, velocity) = through(&spec.helm, &sky.rows, &near, 3600.0, 0, &told, 7).unwrap();
    assert!(velocity.y.abs() > 3.0, "{velocity:?}");
}
