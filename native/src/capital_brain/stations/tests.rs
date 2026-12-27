// A capital's way round stations: what counts as ahead, which side it takes, that a slow hull gets past with room by a simple
// model of its helm, and what stays as it was (test builds only, outside the kernel's engine-free guard).
use std::sync::Arc;

use super::*;
use crate::capital_brain::{CapitalSpec, EXIT_AHEAD, EXIT_UNKNOWN, STATE_WITHDRAW};
use crate::capital_brain::clear_shot::tests::{SHIP, Sky as Space, ship};
use crate::keep_out::KeepOut;
use crate::rows::Surfaces;
use crate::surface::from_packed;

const ZERO: Vector3 = Vector3::ZERO;
const STATION: [f64; 3] = [500.0, 500.0, 3000.0];
const CRUISE: f32 = 60.0;
// 4.5 km short of the station's face.
const NEAR: Vector3 = Vector3::new(0.0, 0.0, -4000.0);

fn v(x: f32, y: f32, z: f32) -> Vector3 {
    Vector3::new(x, y, z)
}

// A kilometer and a half of hull that turns 1 degree a second and hardly slides.
fn slow(body: i64) -> CapitalSpec {
    let mut spec = ship(body, true);
    spec.helm.cap.a_main = 1.2;
    spec.helm.cap.a_retro = 0.6;
    (spec.helm.cap.a_rcs_x, spec.helm.cap.a_rcs_y) = (0.1, 0.1);
    spec.helm.cap.rate_max = v(0.0175, 0.0175, 0.0175);
    spec.helm.cap.alpha_max = v(0.003, 0.003, 0.003);
    spec
}

// The ship of `spec` cruising along -z at `aside` off the line through the middle of a station 9 km ahead, that lies across it.
fn cruising(spec: CapitalSpec, aside: Vector3) -> Space {
    let mut sky = Space::new(&[(1, aside, 0, SHIP), (3, v(0.0, 0.0, -9000.0), 0, [STATION[2], STATION[1], STATION[0]])], &[spec]);
    sky.helms = true;
    sky.rows.velocities[0] = v(0.0, 0.0, -CRUISE);
    (sky.job.entries[0].helm.heading, sky.job.entries[0].helm.velocity) = (v(0.0, 0.0, -1.0), v(0.0, 0.0, -CRUISE));
    sky
}

// How near the ship at row 0 is to the station's hull, m.
fn gap(sky: &Space) -> f64 {
    let (p, at, half) = (sky.rows.positions[0], sky.rows.positions[1], [STATION[2], STATION[1], STATION[0]]);
    let d = sub(p, at);
    let out = |x: f32, h: f64| (f64::from(x.abs()) - h).max(0.0);
    (out(d.x, half[0]).powi(2) + out(d.y, half[1]).powi(2) + out(d.z, half[2]).powi(2)).sqrt()
}

// The detour of the ship at row 0 on `course`.
fn asked(sky: &Space, course: &Course) -> Option<(Vector3, Vector3)> {
    let row = |body: i64| sky.rows.body_ids.iter().position(|&b| b == body).map_or(-1, |r| r as i64);
    detour(&sky.job.entries[0].spec.helm, &sky.rows, &row, 0, &Fixed { fields: &[], gates: &sky.job.gates, points: &sky.job.points, hulls: true }, course, 7)
}

fn along(wish: Vector3, to_go: f64) -> Course {
    Course { heading: normalized(wish), wish, to_go, waits: false, previous: None }
}

#[test]
fn ships_of_two_sizes_pass_a_station_ahead_with_room_and_take_up_their_course_again() {
    for (name, spec) in [("quick", ship(1, true)), ("slow", slow(1))] {
        for aside in [ZERO, v(900.0, 200.0, 0.0), v(-2500.0, -400.0, 0.0)] {
            let mut sky = cruising(spec.clone(), aside);
            let mut least = f64::INFINITY;
            for _ in 0..400 {
                sky.fly(1.0);
                least = least.min(gap(&sky));
            }
            let (at, own) = (sky.at(1), sky.rows.velocities[0]);
            assert!(least > 150.0, "{name} from {aside:?}: {least:.0} m from the hull");
            assert!(at.z < -12000.0, "{name} from {aside:?} is past it: {at:?}");
            assert!(length(sub(own, v(0.0, 0.0, -CRUISE))) < 3.0, "{name} flies its course again: {own:?}");
            assert!(sky.job.entries[0].helm.detour.is_none());
        }
    }
}

#[test]
fn a_slow_hull_that_comes_on_a_station_too_near_to_turn_slows_first() {
    // 4 km short of the hull at 60 m/s: a quarter turn alone takes it 5.4 km.
    let mut sky = cruising(slow(1), v(200.0, 0.0, -4500.0));
    let (mut least, mut slowest) = (f64::INFINITY, f64::INFINITY);
    for _ in 0..600 {
        sky.fly(1.0);
        least = least.min(gap(&sky));
        slowest = slowest.min(f64::from(length(sky.rows.velocities[0])));
    }
    assert!(slowest < 45.0, "it slows: {slowest:.0} m/s");
    assert!(least > 150.0, "{least:.0} m from the hull");
    assert!(sky.at(1).z < -12000.0, "and gets past it: {:?}", sky.at(1));
}

#[test]
fn a_station_beside_behind_or_beyond_its_goal_bends_nothing() {
    let sky = cruising(ship(1, true), NEAR);
    assert!(asked(&sky, &along(v(0.0, 0.0, -CRUISE), f64::INFINITY)).is_some());
    assert!(asked(&sky, &along(v(0.0, 0.0, -CRUISE), 2000.0)).is_none(), "it stops well short of it");
    let past = cruising(ship(1, true), v(0.0, 900.0, -4000.0));
    assert!(asked(&past, &along(v(0.0, 0.0, -CRUISE), f64::INFINITY)).is_none(), "it passes 400 m over it");
    let mut away = cruising(ship(1, true), NEAR);
    away.rows.velocities[0] = v(0.0, 0.0, CRUISE);
    assert!(asked(&away, &along(v(0.0, 0.0, CRUISE), f64::INFINITY)).is_none());
    // Ships are not stations: they fly on, and other rules keep them apart.
    let mut other = cruising(ship(1, true), NEAR);
    other.rows.rigid[1] = true;
    assert!(asked(&other, &along(v(0.0, 0.0, -CRUISE), f64::INFINITY)).is_none());
}

#[test]
fn a_wreck_is_passed_where_it_drifts_to() {
    let mut sky = cruising(ship(1, true), NEAR);
    (sky.rows.rigid[1], sky.rows.flags[1]) = (true, sky.rows.flags[1] | FLAG_HULK);
    let on = along(v(0.0, 0.0, -CRUISE), f64::INFINITY);
    assert!(asked(&sky, &on).is_some(), "it lies ahead");
    sky.rows.velocities[1] = v(0.0, 20.0, 0.0);
    assert!(asked(&sky, &on).is_none(), "it will have drifted off");
    sky.rows.positions[1] = v(0.0, -1500.0, -9000.0);
    assert!(asked(&sky, &on).is_some(), "it will have drifted in");
}

#[test]
fn a_ship_stops_in_time_before_a_station_it_attacks() {
    // It closes at 40 m/s on a station it fights from 3.2 km off its middle, 2.2 km off its hull.
    for (name, spec, broadside) in [("quick", ship(1, true), false), ("slow", slow(1), true)] {
        let mut sky = cruising(spec, ZERO);
        let mut least = f64::INFINITY;
        for _ in 0..(400 * 5) {
            let left = f64::from(sky.at(1).z) + 9000.0 - 3200.0;
            let wish = v(0.0, 0.0, -(left / 20.0).clamp(-40.0, 40.0) as f32);
            // Near enough to fight, one that fights broadside turns its flank to it.
            let heading = if broadside && left < 600.0 { v(1.0, 0.0, 0.0) } else { v(0.0, 0.0, -1.0) };
            let bent = asked(&sky, &Course { heading, wish, to_go: left.max(0.0), waits: false, previous: None });
            let e = &mut sky.job.entries[0];
            (e.helm.heading, e.helm.velocity) = (heading, wish);
            e.helm.detour = bent;
            sky.drift(0.2);
            least = least.min(gap(&sky));
        }
        assert!(least > 400.0, "{name}: {least:.0} m off the hull");
        assert!(length(sky.rows.velocities[0]) < 12.0, "{name} has all but stopped: {:?}", sky.rows.velocities[0]);
        assert!((f64::from(sky.at(1).z) + 5800.0).abs() < 1200.0, "{name} near where it fights: {:?}", sky.at(1));
    }
}

#[test]
fn a_goal_at_the_hull_is_stopped_short_of() {
    let sky = cruising(ship(1, true), NEAR);
    assert!(asked(&sky, &along(v(0.0, 0.0, -CRUISE), 4400.0)).is_none(), "far off it flies on");
    let mut near = cruising(ship(1, true), v(0.0, 0.0, -8000.0));
    near.rows.velocities[0] = ZERO;
    let (_, there) = asked(&near, &along(v(0.0, 0.0, -CRUISE), 480.0)).expect("its goal lies at the hull");
    assert!(length(there) < 25.0 && there.x == 0.0, "slows: {there:?}");
}

#[test]
fn nearer_than_its_room_it_only_comes_no_nearer() {
    // 150 m over the hull, less than its own length.
    let mut sky = cruising(ship(1, true), v(0.0, 650.0, -9000.0));
    sky.rows.velocities[0] = ZERO;
    assert!(asked(&sky, &along(v(CRUISE, 0.0, 0.0), f64::INFINITY)).is_none(), "along the hull");
    assert!(asked(&sky, &along(v(0.0, CRUISE, 0.0), f64::INFINITY)).is_none(), "away from it");
    let (_, bent) = asked(&sky, &along(v(0.0, -CRUISE, 0.0), f64::INFINITY)).expect("not into it");
    assert!(bent.y > -1.0, "{bent:?}");
}

#[test]
fn a_captain_that_looks_for_a_clear_shot_is_stopped_but_not_led_round() {
    let mut sky = cruising(ship(1, true), v(0.0, 0.0, -7400.0));
    let course = Course { waits: true, ..along(v(0.0, 0.0, -CRUISE), f64::INFINITY) };
    let aside = normalized(v(0.05, 0.0, -1.0));
    let (kept, _) = asked(&sky, &Course { heading: aside, ..course }).expect("it comes too fast");
    assert_eq!(kept, aside, "nearly on its way, its bow stays as told");
    let (bow, there) = asked(&sky, &course).expect("it comes too fast");
    assert!(bow.z < -0.99 && there.x == 0.0 && there.y == 0.0 && length(there) < 45.0, "{bow:?} {there:?}");
    sky.rows.velocities[0] = ZERO;
    assert!(asked(&sky, &Course { waits: true, ..along(v(0.0, 0.0, -10.0), f64::INFINITY) }).is_none(), "slow enough");
}

#[test]
fn lying_against_the_hull_it_slides_off_and_does_not_turn() {
    let mut near = cruising(ship(1, true), ZERO);
    near.rows.positions[0] = add(near.rows.positions[1], v(0.0, 0.0, 560.0));
    near.rows.velocities[0] = ZERO;
    let on = along(v(0.0, 0.0, -CRUISE), f64::INFINITY);
    let (bow, off) = asked(&near, &on).expect("it lies in the hull's way");
    assert_eq!(bow, on.heading);
    assert!(off.z > 1.0 && length(off) < 10.1, "away from it, slowly: {off:?}");
    let (_, still) = asked(&near, &Course { waits: true, ..on }).expect("it does not press on");
    assert_eq!(still, ZERO);
}

#[test]
fn it_keeps_the_side_it_took() {
    // A station that lies 100 m off to one side of its way: the short way round is the other, but it flies the long one already.
    let mut sky = cruising(ship(1, true), NEAR);
    sky.rows.positions[1] = v(0.0, 100.0, -9000.0);
    let taken = scale(normalized(v(0.0, 0.45, -1.0)), CRUISE);
    sky.rows.velocities[0] = taken;
    let course = Course { previous: Some(taken), ..along(v(0.0, 0.0, -CRUISE), f64::INFINITY) };
    let (_, kept) = asked(&sky, &course).unwrap();
    assert!(length(sub(kept, taken)) < 0.01, "{kept:?}");
}

#[test]
fn a_turning_drum_counts_as_the_round_it_sweeps() {
    // One arm along the drum's x, flown past along its axis where the arm is not now.
    let mut sky = cruising(ship(1, true), v(0.0, 2500.0, -4000.0));
    let arm = [0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 3000.0, 50.0, 50.0];
    for (spin, bends) in [(0.0, false), (0.1, true)] {
        let mut surfaces: Surfaces = (**sky.rows.surfaces.as_ref().unwrap()).clone();
        surfaces.insert(3, Arc::new(from_packed(&arm, spin)));
        sky.rows.surfaces = Some(Arc::new(surfaces));
        assert_eq!(asked(&sky, &along(v(0.0, 0.0, -CRUISE), f64::INFINITY)).is_some(), bends, "spin {spin}");
    }
}

#[test]
fn drifting_at_a_station_it_turns_its_mains_onto_the_change() {
    // Told to hold still in space, it still has its speed: 60 m/s at a hull 700 m ahead.
    let sky = cruising(ship(1, true), v(0.0, 0.0, -7800.0));
    let (bow, wish) = asked(&sky, &along(v(0.0, 40.0, 0.0), f64::INFINITY)).expect("it drifts at the hull");
    assert!(bow.z > 0.8 && wish == v(0.0, 40.0, 0.0), "{bow:?} {wish:?}");
}

#[test]
fn the_rounds_entry_is_where_it_comes_as_near_as_told() {
    let enters = |a: [f64; 3], b: [f64; 3]| enters_round(a, b, 100.0, -50.0, 50.0);
    assert_eq!(enters([-300.0, 0.0, 0.0], [100.0, 0.0, 0.0]), Some(0.5));
    assert_eq!(enters([0.0, 0.0, 150.0], [0.0, 0.0, -50.0]), Some(0.5), "through its end");
    assert_eq!(enters([0.0, 0.0, 0.0], [500.0, 0.0, 0.0]), Some(0.0), "from inside");
    assert_eq!(enters([-300.0, 0.0, 60.0], [300.0, 0.0, 60.0]), None, "over its end");
    assert_eq!(enters([-300.0, 101.0, 0.0], [300.0, 101.0, 0.0]), None, "beside it");
    assert_eq!(enters([-300.0, 0.0, 0.0], [-101.0, 0.0, 0.0]), None, "short of it");
}

#[test]
fn a_station_or_a_wreck_on_a_straight_way_is_seen_and_a_ship_is_not() {
    let mut sky = cruising(ship(1, true), NEAR);
    let taken = |sky: &Space, to: Vector3, wide: f64| {
        let row = |body: i64| sky.rows.body_ids.iter().position(|&b| b == body).map_or(-1, |r| r as i64);
        on_way(&sky.rows, &row, &sky.job.gates, sky.at(1), to, wide)
    };
    // The station's face is at -8500 m, its side 500 m off the way.
    assert!(taken(&sky, v(0.0, 0.0, -8600.0), 100.0));
    assert!(!taken(&sky, v(0.0, 0.0, -8000.0), 100.0), "it ends before it");
    assert!(taken(&sky, v(0.0, 0.0, -8000.0), 600.0), "too wide for the gap");
    sky.rows.positions[0].y = 700.0;
    assert!(!taken(&sky, v(0.0, 700.0, -12000.0), 150.0), "it passes over it");
    assert!(taken(&sky, v(0.0, 700.0, -12000.0), 250.0));
    sky.rows.rigid[1] = true;
    assert!(!taken(&sky, v(0.0, 0.0, -12000.0), 250.0), "a ship flies on: the captain looks at those himself");
    sky.rows.flags[1] |= FLAG_HULK;
    assert!(taken(&sky, v(0.0, 0.0, -12000.0), 250.0), "a wreck does not");
}

#[test]
fn a_ship_running_into_its_own_point_is_not_led_off_it() {
    for exit in [EXIT_UNKNOWN, EXIT_AHEAD] {
        let mut sky = cruising(ship(1, true), NEAR);
        let s = &mut sky.job.entries[0].status;
        (s.break_off, s.run_mps, s.exit, s.exit_at) = (true, 120.0, exit, [0.0, 0.0, -6500.0]);
        sky.fly(1.0);
        let e = &sky.job.entries[0];
        assert_eq!(e.memory.state, STATE_WITHDRAW);
        assert_eq!(e.helm.detour.is_none(), exit == EXIT_AHEAD, "exit {exit}: {:?}", e.helm.detour);
    }
}

// How near a sphere of the ship's half width comes to an arm of the gate, m.
fn arm_gap(sky: &Space) -> f64 {
    crate::surface::nearest_of_row(&sky.job.gates, 0, sky.rows.positions[0]).map_or(f64::INFINITY, |(_, d)| d)
}

#[test]
fn a_captain_goes_round_the_arms_of_a_gate_and_not_on_its_way_in_through_the_mouth() {
    use crate::gate_rows::tests::{HALF_LONG, gate};
    // Across the top arm, and end on at it.
    for (named, spec) in [("quick", ship(1, true)), ("slow", slow(1))] {
        for at in [v(-HALF_LONG as f32, -800.0, -9000.0), v(0.0, 800.0, -9000.0)] {
            let mut sky = cruising(spec.clone(), ZERO);
            sky.rows.positions[1] = v(0.0, 90_000.0, 0.0);
            sky.job.gates = Arc::new(gate(at));
            let mut least = f64::INFINITY;
            for _ in 0..400 {
                sky.fly(1.0);
                least = least.min(arm_gap(&sky));
            }
            assert!(least > 150.0, "{named}, the gate at {at:?}: {least:.0} m from an arm");
            assert!(sky.at(1).z < -12000.0, "{named}, the gate at {at:?}: past it: {:?}", sky.at(1));
        }
    }
    // Its control flies it down the middle: told to close in, it holds its line.
    let mut sky = cruising(ship(1, true), ZERO);
    sky.rows.positions[1] = v(0.0, 90_000.0, 0.0);
    sky.job.gates = Arc::new(gate(v(0.0, 0.0, -9000.0)));
    let status = &mut sky.job.entries[0].status;
    (status.mode, status.close_in) = (crate::capital_brain::MODE_HELD, true);
    sky.fly(200.0);
    assert!(sky.at(1).z < -11000.0 && f64::from(sky.at(1).x.hypot(sky.at(1).y)) < 1.0, "straight through: {:?}", sky.at(1));
}

#[test]
fn a_way_through_the_arms_of_a_gate_is_taken_and_one_through_its_mouth_is_not() {
    use crate::gate_rows::tests::gate;
    let sky = cruising(ship(1, true), ZERO);
    let gates = gate(v(20_000.0, 0.0, 0.0));
    let taken = |from: Vector3, to: Vector3, wide: f64| on_way(&sky.rows, &|_| -1, &gates, from, to, wide);
    assert!(taken(v(18_000.0, 800.0, 600.0), v(22_000.0, 800.0, 600.0), 10.0));
    assert!(!taken(v(20_000.0, 0.0, -3000.0), v(20_000.0, 0.0, 3000.0), 500.0));
}

// --- jump points ---------------------------------------------------------------------------------------------------------

const MOUTH_M: f64 = 1239.0;
const DEEP_M: f64 = 1983.0;

// A big ship's point whose mouth, `ahead` m along -z and `aside` off it, opens toward the origin; body 9 opened it.
fn point(ahead: f64, aside: f64, exempt: &[i64]) -> Points {
    let k = KeepOut { a: [aside, 0.0, -ahead], b: [aside, 0.0, -ahead - DEEP_M], radius: MOUTH_M + 300.0, mouth: MOUTH_M, flat: false, exempt: exempt.to_vec() };
    Points::place(&[k], [0.0; 3])
}

// A warship that flies 120 m/s along -z after one that gains speed, so its captain wants 250.
fn chaser(points: Points) -> Space {
    let mut spec = ship(1, true);
    (spec.helm.cap.a_main, spec.helm.cap.a_retro) = (9.0, 5.0);
    let mut sky = Space::new(&[(1, ZERO, 0, SHIP)], &[spec]);
    sky.helms = true;
    sky.rows.velocities[0] = v(0.0, 0.0, -120.0);
    (sky.job.entries[0].helm.heading, sky.job.entries[0].helm.velocity) = (v(0.0, 0.0, -1.0), v(0.0, 0.0, -250.0));
    sky.job.points = points;
    sky
}

// How far the ship at row 0 is outside the funnel of `point(ahead, aside, _)` itself, m.
fn off_funnel(sky: &Space, ahead: f64, aside: f64) -> f64 {
    let at = sky.rows.positions[0];
    let (deep, off) = (-f64::from(at.z) - ahead, libm::hypot(f64::from(at.x) - aside, f64::from(at.y)));
    let along = (-deep).max(deep - DEEP_M).max(0.0);
    let wall = if deep < 0.45 * DEEP_M { MOUTH_M } else { 0.48 * MOUTH_M };
    libm::hypot(along, (off - wall).max(0.0))
}

#[test]
fn a_ship_that_chases_another_to_its_jump_point_keeps_out_of_the_funnel() {
    for (ahead, aside) in [(4000.0, 0.0), (5000.0, 0.0), (4500.0, 900.0), (4000.0, -1700.0)] {
        let mut sky = chaser(point(ahead, aside, &[9]));
        let mut least = f64::INFINITY;
        for _ in 0..(35 * 4) {
            sky.fly(0.25);
            least = least.min(off_funnel(&sky, ahead, aside));
        }
        assert!(least > sky.rows.radii[0], "from {ahead} m, {aside} m aside: {least:.0} m from the funnel");
        // The point folds, and it takes up its course again.
        sky.job.points = Points::default();
        sky.fly(90.0);
        assert!(sky.rows.velocities[0].z < -240.0 && sky.job.entries[0].helm.detour.is_none(), "{:?}", sky.rows.velocities[0]);
    }
}

#[test]
fn a_ship_that_goes_through_a_jump_point_flies_straight_in() {
    let mut sky = chaser(point(4000.0, 0.0, &[1, 9]));
    sky.fly(20.0);
    assert!(sky.job.entries[0].helm.detour.is_none());
    assert!(sky.at(1).x.abs() < 1.0 && sky.at(1).z < -3000.0, "{:?}", sky.at(1));
}

#[test]
fn a_ship_beside_or_past_a_jump_point_flies_on() {
    for (ahead, aside) in [(4000.0, 2200.0), (-2600.0, 0.0)] {
        let mut sky = chaser(point(ahead, aside, &[9]));
        sky.fly(10.0);
        assert!(sky.job.entries[0].helm.detour.is_none(), "{ahead} m ahead, {aside} m aside");
    }
}

#[test]
fn a_move_for_a_clear_shot_minds_the_jump_points_alone() {
    let mut sky = cruising(ship(1, true), NEAR);
    let course = along(v(0.0, 0.0, -CRUISE), f64::INFINITY);
    let moves = |sky: &Space| past_points(&sky.job.entries[0].spec.helm, &sky.rows, 0, &sky.job.points, (course.heading, course.wish), None, 7);
    assert!(asked(&sky, &course).is_some() && moves(&sky).is_none(), "it goes round the station by itself");
    sky.job.points = point(7500.0, 0.0, &[9]);
    assert!(moves(&sky).is_some());
}
