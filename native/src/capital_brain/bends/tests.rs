// How a big hull bends its way between rocks at speed (test builds only, outside the kernel's engine-free guard).
use super::*;
use crate::capital_brain::clear_shot::tests::{LONG, OURS, Sky, ship, v};
use crate::capital_brain::gaps::{Told, through};

const AHEAD: Vector3 = Vector3::new(0.0, 0.0, -1.0);
const RANGE_M: f64 = 3600.0;
const MPS: f32 = 60.0;

// A hull of `half` cruising ahead from the origin among `rocks`, on `previous` until now: the bow and velocity it is given.
fn asked(spec: &HelmSpec, half: [f64; 3], own: Vector3, rocks: &[(Vector3, f64)], previous: Option<Vector3>) -> (Vector3, Vector3) {
    let mut sky = Sky::new(&[(1, Vector3::ZERO, OURS, half)], &[]);
    sky.rows.velocities[0] = own;
    for &(p, radius) in rocks {
        sky.rock(p, radius);
    }
    let near: Vec<i32> = (1..=rocks.len() as i32).collect();
    let told = Told { heading: AHEAD, wish: scale(AHEAD, MPS), previous, to_go: f64::INFINITY };
    through(spec, &sky.rows, &near, RANGE_M, 0, &told, 7).unwrap()
}

// How near the line along `velocity` from the origin comes to `p`, m.
fn aside(velocity: Vector3, p: Vector3) -> f64 {
    let line = normalized(velocity);
    f64::from(length(sub(p, scale(line, dot(p, line)))))
}

#[test]
fn it_bends_round_a_rock_in_its_way_without_slowing() {
    let spec = ship(1, true).helm;
    let rock = v(0.0, 0.0, -2500.0);
    let (bow, velocity) = asked(&spec, LONG, scale(AHEAD, MPS), &[(rock, 150.0)], None);
    assert!((length(velocity) - MPS).abs() < 0.1 && dot(bow, velocity) > 0.999 * MPS, "bow first, at the speed it was told: {bow:?} {velocity:?}");
    assert!(aside(velocity, rock) > LONG[0] + 150.0, "{:.0} m", aside(velocity, rock));
    assert!(dot(bow, AHEAD) > 0.9, "no further off its way than it has to: {bow:?}");
}

#[test]
fn with_its_own_way_open_it_flies_that_and_else_the_line_it_flies() {
    let spec = ship(1, true).helm;
    let own = normalized(v(0.3, 0.0, -1.0));
    let beside = [(v(1500.0, 1500.0, -1500.0), 50.0)];
    let (bow, _) = asked(&spec, LONG, scale(AHEAD, MPS), &beside, Some(scale(own, MPS)));
    assert_eq!(bow, AHEAD);
    let ahead = [(v(0.0, 0.0, -2500.0), 150.0)];
    let (bow, _) = asked(&spec, LONG, scale(own, MPS), &ahead, Some(scale(own, MPS)));
    assert!(dot(bow, own) > 0.9999, "{bow:?}");
}

#[test]
fn a_flat_hull_goes_through_a_slot_that_a_tall_one_goes_round() {
    let spec = ship(1, true).helm;
    let slot: Vec<_> = (-3..=3).flat_map(|k| [250.0, -250.0].map(|y| (v(150.0 * k as f32, y, -2500.0), 60.0))).collect();
    let (flat, _) = asked(&spec, [420.0, 85.0, 640.0], scale(AHEAD, MPS), &slot, None);
    let (tall, _) = asked(&spec, [85.0, 420.0, 640.0], scale(AHEAD, MPS), &slot, None);
    assert_eq!(flat, AHEAD);
    assert!(dot(tall, AHEAD) < 0.99, "{tall:?}");
}

#[test]
fn at_rest_it_turns_onto_its_line_before_it_pushes() {
    let spec = ship(1, true).helm;
    let line = scale(normalized(v(0.7, 0.0, -1.0)), MPS);
    let (bow, velocity) = asked(&spec, LONG, Vector3::ZERO, &[(v(0.0, 0.0, -2000.0), 150.0)], Some(line));
    assert!(dot(bow, AHEAD) < 0.95 && length(velocity) < 0.1, "{bow:?} {velocity:?}");
}

#[test]
fn a_hull_with_weak_retros_is_never_told_to_slow() {
    let spec = HelmSpec { retros: false, weak_retros: true, ..ship(1, true).helm };
    // Rocks across its whole way, too near to bend round: it takes what keeps it off them longest.
    let wall: Vec<_> = (-6..=6).flat_map(|i| (-6..=6).map(move |j| (v(300.0 * i as f32, 300.0 * j as f32, -1600.0), 100.0))).collect();
    for rocks in [&wall[..], &[(v(0.0, 0.0, -2500.0), 150.0)]] {
        let (_, velocity) = asked(&spec, LONG, scale(AHEAD, MPS), rocks, None);
        assert!(length(velocity) > MPS - 0.1, "{velocity:?}");
    }
    assert!(stop_m(&spec, 60.0) > 60.0 * turn_s(&spec, std::f64::consts::PI), "turning about is part of the way it stops in");
}
