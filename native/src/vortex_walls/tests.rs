// Who goes through a vortex's wall, outside its engine-free guard (test builds only).
use super::*;
use crate::rows::FLAG_RIGID;

const DT: f64 = 1.0 / 60.0;
const LIVE: u32 = FLAG_RIGID | FLAG_HULL_ACTIVE;

fn v(x: f32, y: f32, z: f32) -> Vector3 {
    Vector3::new(x, y, z)
}

// A funnel 600 m by 400 m across its half axes and 1200 m deep, its wall straight from the rim to the base's middle.
fn funnel(shown: f64) -> Wall {
    let depths = (0..=32).map(|k| 1200.0 * shown * (1.0 - f64::from(k) / 32.0)).collect();
    Wall { id: 7, basis: Basis::IDENTITY, origin: Vector3::ZERO, half: [600.0, 400.0], shown, velocity: Vector3::ZERO, depths }
}

fn row(at: Vector3, velocity: Vector3, flags: u32) -> Rows {
    Rows {
        body_ids: vec![2],
        positions: vec![at],
        velocities: vec![velocity],
        bases: vec![Basis::IDENTITY],
        radii: vec![8.0],
        flags: vec![flags],
        rigid: vec![true],
        node_count: 1,
        ..Rows::default()
    }
}

// How often a ship that flies from `at` at `velocity` for `ticks` goes through the wall.
fn crossings(walls: &mut Walls, wall: &Wall, at: Vector3, velocity: Vector3, ticks: usize) -> usize {
    (0..ticks)
        .map(|k| {
            let now = add(at, scale(velocity, (k as f64 * DT) as f32));
            walls.step(std::slice::from_ref(wall), &row(now, velocity, LIVE), &[0], DT).len()
        })
        .sum()
}

#[test]
fn a_ship_that_flies_through_the_wall_is_found_however_fast() {
    for speed in [20.0f32, 300.0, 3000.0, 30000.0] {
        let ticks = (1600.0 / (f64::from(speed) * DT)) as usize + 2;
        let from_outside = crossings(&mut Walls::default(), &funnel(1.0), v(-800.0, 0.0, 600.0), v(speed, 0.0, 0.0), ticks);
        assert!(from_outside >= 1, "{speed} m/s across: {from_outside}");
        let from_inside = crossings(&mut Walls::default(), &funnel(1.0), v(0.0, 0.0, 300.0), v(speed, 0.0, 0.0), ticks);
        assert_eq!(from_inside, 1, "{speed} m/s from the inside");
        let through_the_base = crossings(&mut Walls::default(), &funnel(1.0), v(0.0, 0.0, 1400.0), v(0.0, 0.0, -speed), ticks);
        assert_eq!(through_the_base, 1, "{speed} m/s from behind");
    }
}

#[test]
fn the_mouth_is_open_and_the_space_round_the_funnel_free() {
    let mut walls = Walls::default();
    assert_eq!(crossings(&mut walls, &funnel(1.0), v(100.0, 50.0, -500.0), v(0.0, 0.0, 300.0), 200), 0, "in by the mouth");
    let mut walls = Walls::default();
    assert_eq!(crossings(&mut walls, &funnel(1.0), v(620.0, 0.0, -900.0), v(0.0, 0.0, 300.0), 500), 0, "beside the rim");
    let mut walls = Walls::default();
    assert_eq!(crossings(&mut walls, &funnel(1.0), v(-900.0, 0.0, -10.0), v(300.0, 0.0, 0.0), 500), 0, "across before the mouth");
    let mut walls = Walls::default();
    assert_eq!(crossings(&mut walls, &funnel(0.3), v(-900.0, 0.0, 500.0), v(300.0, 0.0, 0.0), 500), 0, "past one hardly unfolded");
}

#[test]
fn a_wall_that_moves_over_a_ship_kills_nobody() {
    let mut walls = Walls::default();
    let ship = row(v(300.0, 0.0, 500.0), Vector3::ZERO, LIVE);
    for k in 1..=40 {
        assert!(walls.step(&[funnel(f64::from(k) / 40.0)], &ship, &[0], DT).is_empty());
    }
}

#[test]
fn a_ship_put_elsewhere_has_not_flown_there() {
    let mut walls = Walls::default();
    assert!(walls.step(&[funnel(1.0)], &row(v(0.0, 0.0, 300.0), v(0.0, 0.0, 60.0), LIVE), &[0], DT).is_empty(), "first seen inside");
    assert!(walls.step(&[funnel(1.0)], &row(v(0.0, 0.0, 1300.0), v(0.0, 0.0, 60.0), LIVE), &[0], DT).is_empty());
}

#[test]
fn a_moving_vortex_counts_by_its_own_frame() {
    let mut walls = Walls::default();
    let drift = v(7000.0, 0.0, 0.0);
    for k in 0..200 {
        let by = scale(drift, (f64::from(k) * DT) as f32);
        let wall = Wall { origin: by, velocity: drift, ..funnel(1.0) };
        let beside = row(add(by, v(700.0, 0.0, 300.0)), drift, LIVE);
        assert!(walls.step(&[wall], &beside, &[0], DT).is_empty(), "both drift together");
    }
}

#[test]
fn a_long_hull_dies_by_its_bow_and_one_not_in_play_never() {
    let wall = funnel(1.0);
    let run = |walls: &mut Walls| {
        (0..300).map(|k| {
            let now = v(-550.0, 0.0, 1500.0 - 2.0 * k as f32); // its bow (-z) goes into the slanting wall
            walls.step(std::slice::from_ref(&wall), &row(now, v(0.0, 0.0, -120.0), LIVE), &[0], DT).len()
        })
        .sum::<usize>()
    };
    assert_eq!(run(&mut Walls::default()), 0, "its middle stays behind the wall");
    let mut long = Walls::default();
    long.reach.insert(2, 900.0);
    assert!(run(&mut long) >= 1, "its bow does not");
    for flags in [LIVE | FLAG_TIER, LIVE | FLAG_SHELTERED, FLAG_RIGID] {
        let mut walls = Walls::default();
        for z in [20, 0, -20] {
            let ship = row(v(0.0, 0.0, 1200.0 + z as f32), v(0.0, 0.0, -1200.0), flags);
            assert!(walls.step(std::slice::from_ref(&wall), &ship, &[0], DT).is_empty());
        }
    }
}

#[test]
fn a_hull_whose_length_becomes_known_across_the_wall_has_not_flown_through_it() {
    let wall = funnel(1.0);
    let ship = row(v(0.0, 0.0, -500.0), v(0.0, 0.0, 60.0), LIVE); // before the mouth, its stern 1300 m deep, past the base
    let mut walls = Walls::default();
    assert!(walls.step(std::slice::from_ref(&wall), &ship, &[0], DT).is_empty());
    walls.reach.insert(2, 1800.0);
    assert!(walls.step(std::slice::from_ref(&wall), &ship, &[0], DT).is_empty(), "just listed");
    assert!(walls.step(std::slice::from_ref(&wall), &ship, &[0], DT).is_empty());
    walls.reach.clear();
    assert!(walls.step(std::slice::from_ref(&wall), &ship, &[0], DT).is_empty(), "listed no more");
}
