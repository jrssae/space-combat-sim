// What a dock sees coming: a lane is met by what lies across it when the fighter gets there, not by what is merely near.
use std::collections::HashMap;
use std::sync::Arc;

use godot::builtin::{Basis, Vector3};

use super::super::{EVENT_LIFTED, EVENT_NONE, EVENT_RELEASED, PHASE_LAUNCH, PHASE_RETURN, step_row};
use super::*;
use crate::rows::{FLAG_RIGID, ROLE_SURFACE};
use crate::surface::from_packed;

const OWN: i64 = 1;
const RADIUS: f64 = 8.0;
const DT: f64 = 1.0 / 60.0;

fn v(x: f32, y: f32, z: f32) -> Vector3 {
    Vector3::new(x, y, z)
}

// Hulls as boxes: body, place, velocity, half its size.
fn hulls(list: &[(i64, Vector3, Vector3, [f64; 3])]) -> Rows {
    let mut rows = Rows::default();
    let mut surfaces = HashMap::new();
    for &(id, at, velocity, half) in list {
        rows.body_ids.push(id);
        rows.ids.push(id);
        rows.positions.push(at);
        rows.velocities.push(velocity);
        rows.bases.push(Basis::IDENTITY);
        rows.angular.push(Vector3::ZERO);
        rows.radii.push((half[0] * half[0] + half[1] * half[1] + half[2] * half[2]).sqrt());
        rows.roles.push(ROLE_SURFACE);
        rows.flags.push(FLAG_RIGID);
        let volume = [0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, half[0], half[1], half[2]];
        surfaces.insert(id, Arc::new(from_packed(&volume, 0.0)));
    }
    rows.surfaces = Some(Arc::new(surfaces));
    rows
}

// A big ship's own box and a warship of 200 x 100 x 800 m at `at`, moving with `velocity`.
fn beside(at: Vector3, velocity: Vector3) -> Rows {
    hulls(&[(OWN, Vector3::ZERO, Vector3::ZERO, [60.0, 60.0, 300.0]), (2, at, velocity, [100.0, 50.0, 400.0])])
}

fn carrier(velocity: Vector3) -> Carrier {
    Carrier { position: Vector3::ZERO, basis: Basis::IDENTITY, velocity, spin: Vector3::ZERO, swinging: false, thrust: Vector3::ZERO }
}

// A bay in the bow, its mouth 300 m ahead of the middle, its launches running out 300 m, a little up.
fn bow_bay(phase: i32, lift_m: f32) -> Row {
    let mut row = Row::bay(phase, v(0.0, 0.0, -270.0), Basis::IDENTITY, v(0.0, 0.0, -1.0), 90.0, 70.0, lift_m, Vector3::ZERO);
    row.set_run_out(v(0.0, 0.07, -1.0), 300.0, 0.0);
    row
}

fn out_is_met(rows: &Rows, velocity: Vector3) -> bool {
    let wrecks = Rows::default();
    met_out(&bow_bay(PHASE_LAUNCH, 0.0), &carrier(velocity), Vector3::ZERO, RADIUS, &hulls_about(rows, &wrecks, OWN, Vector3::ZERO, Vector3::ZERO))
}

#[test]
fn a_hull_across_the_lane_bars_it_and_one_beside_it_does_not() {
    let still = Vector3::ZERO;
    assert!(out_is_met(&beside(v(0.0, 0.0, -1000.0), still), still), "its side 600 m ahead of the middle");
    assert!(!out_is_met(&beside(v(200.0, 0.0, -700.0), still), still), "its flank 100 m beside the lane");
    assert!(!out_is_met(&beside(v(0.0, 0.0, -1700.0), still), still), "farther off than a launch is flown for");
    assert!(!out_is_met(&hulls(&[(OWN, still, still, [60.0, 60.0, 300.0])]), still), "its own hull");
}

#[test]
fn what_counts_is_where_the_hull_is_once_the_fighter_gets_there() {
    let still = Vector3::ZERO;
    assert!(!out_is_met(&beside(v(0.0, 0.0, -900.0), v(100.0, 0.0, 0.0)), still), "it has gone by");
    assert!(out_is_met(&beside(v(-500.0, 0.0, -900.0), v(90.0, 0.0, 0.0)), still), "it comes into the lane");
    // The two carriers close on each other at 150 m/s: nothing is launched between them.
    assert!(out_is_met(&beside(v(0.0, 0.0, -2000.0), v(0.0, 0.0, 50.0)), v(0.0, 0.0, -100.0)));
}

#[test]
fn a_piece_of_a_wreck_in_the_lane_bars_it() {
    let (rows, still) = (Rows::default(), Vector3::ZERO);
    let mut wrecks = hulls(&[(7, v(0.0, 20.0, -600.0), still, [30.0, 20.0, 40.0])]);
    wrecks.add_balls();
    let about = hulls_about(&rows, &wrecks, OWN, still, Vector3::ZERO);
    assert_eq!(about.len(), 1, "the piece once, not its ball too");
    assert!(met_out(&bow_bay(PHASE_LAUNCH, 0.0), &carrier(still), still, RADIUS, &about));
}

#[test]
fn a_station_moves_with_the_worlds_rest_and_a_ship_by_its_own_speed() {
    // The World's frame rides along with a ship at 200 m/s: what stands still goes by at that, and its row says that it stands.
    let (rest, still, wrecks) = (v(200.0, 0.0, 0.0), Vector3::ZERO, Rows::default());
    let met = |rows: &Rows, own: Vector3| {
        let about = hulls_about(rows, &wrecks, OWN, still, rest);
        met_out(&bow_bay(PHASE_LAUNCH, 0.0), &carrier(own), still, RADIUS, &about)
    };
    let mut station = beside(v(0.0, 0.0, -1000.0), still);
    station.flags[1] = 0;
    assert!(met(&station, rest), "a carrier that stands before the station launches into it");
    assert!(!met(&station, still), "one that flies past it at 200 m/s does not");
    assert!(met(&beside(v(0.0, 0.0, -1000.0), rest), rest), "a ship's row has its speed in the frame already");
}

#[test]
fn a_launch_past_its_mouth_is_looked_along_from_where_it_is() {
    let still = Vector3::ZERO;
    let (rows, wrecks) = (beside(v(0.0, 0.0, -1000.0), still), Rows::default());
    let about = hulls_about(&rows, &wrecks, OWN, still, Vector3::ZERO);
    let mut row = bow_bay(PHASE_LAUNCH, 0.0);
    row.phase = PHASE_CLEAR;
    assert!(met_out(&row, &carrier(still), v(0.0, 0.0, -350.0), RADIUS, &about));
    // Its way out led it 200 m up: it passes over.
    assert!(!met_out(&row, &carrier(still), v(0.0, 200.0, -400.0), RADIUS, &about));
    row.barred = true;
    let out = step_row(&mut row, &carrier(still), v(0.0, 0.0, -350.0), v(0.0, 0.0, -70.0), 20.0, 400.0, DT);
    assert_eq!(out.event, EVENT_RELEASED, "its pilot has it at once");
}

#[test]
fn a_barred_launch_waits_on_the_floor_and_goes_once_its_lane_is_clear() {
    let mut row = bow_bay(PHASE_LAUNCH, 30.0);
    row.barred = true;
    let ship = carrier(v(0.0, 0.0, -20.0));
    let step = |row: &mut Row, seconds: f64| {
        (0..(seconds / DT) as i32).map(|_| step_row(row, &ship, Vector3::ZERO, Vector3::ZERO, 20.0, 400.0, DT)).last().unwrap()
    };
    let waits = step(&mut row, 20.0);
    assert_eq!((row.phase, waits.event), (PHASE_LIFT, EVENT_NONE));
    assert!(length(sub(waits.position, v(0.0, 0.0, -270.0))) < 0.01, "up on the floor: {}", waits.position);
    assert!(length(sub(waits.velocity, ship.velocity)) < 0.01, "at rest there");
    row.barred = false;
    let goes = step_row(&mut row, &ship, Vector3::ZERO, Vector3::ZERO, 20.0, 400.0, DT);
    assert_eq!((row.phase, goes.event), (PHASE_LAUNCH, EVENT_LIFTED));
}

#[test]
fn a_fighter_coming_in_sees_what_moves_into_its_lane() {
    let still = Vector3::ZERO;
    let row = bow_bay(PHASE_RETURN, 0.0);
    let met = |rows: &Rows| {
        let wrecks = Rows::default();
        met_in(&row, &carrier(still), v(0.0, 100.0, -900.0), 10.0, RADIUS, &hulls_about(rows, &wrecks, OWN, still, Vector3::ZERO))
    };
    assert!(met(&beside(v(0.0, 0.0, -950.0), still)), "it lies in the lane");
    assert!(met(&beside(v(400.0, 0.0, -950.0), v(-50.0, 0.0, 0.0))), "it moves into the lane");
    assert!(!met(&beside(v(400.0, 0.0, -950.0), still)), "it lies beside it");
    assert!(!met(&beside(v(0.0, 0.0, -1400.0), still)), "it lies behind the fighter");
}

#[test]
fn a_straight_way_is_met_only_as_far_as_it_goes() {
    let (rows, wrecks) = (beside(v(0.0, 0.0, -1000.0), Vector3::ZERO), Rows::default());
    let about = hulls_about(&rows, &wrecks, OWN, Vector3::ZERO, Vector3::ZERO);
    assert!(met_straight(Vector3::ZERO, v(0.0, 0.0, -100.0), 7.0, RADIUS, &about));
    assert!(!met_straight(Vector3::ZERO, v(0.0, 0.0, -100.0), 4.0, RADIUS, &about));
}

#[test]
#[ignore = "a measurement"]
fn lane_check_cost() {
    // Ten warships about, one of them in the lane's reach but clear of it: the whole way is followed.
    let list: Vec<_> = (0..10)
        .map(|k| (k + 1, v(150.0 + 900.0 * k as f32, 0.0, -700.0), v(0.0, 0.0, 10.0), [60.0, 50.0, 400.0]))
        .collect();
    let (rows, wrecks, row) = (hulls(&list), Rows::default(), bow_bay(PHASE_LAUNCH, 0.0));
    let start = std::time::Instant::now();
    let mut met = 0;
    for k in 0..20_000 {
        let c = carrier(v(0.0, 0.0, -(k % 40) as f32));
        met += i32::from(met_out(&row, &c, Vector3::ZERO, RADIUS, &hulls_about(&rows, &wrecks, 99, Vector3::ZERO, Vector3::ZERO)));
    }
    println!("lane check: {:.2} us, {met} met", start.elapsed().as_secs_f64() * 1e6 / 20_000.0);
}

#[test]
#[ignore = "a measurement"]
fn the_way_home_cost() {
    use crate::brain_behaviours::Ship;
    use crate::brain_behaviours::way_out::{Around, Body, WayOut, Wish};
    use crate::brain_maths::Capability;
    let list: Vec<_> = (0..10)
        .map(|k| (k + 1, v(250.0 + 900.0 * k as f32, 0.0, -700.0), v(0.0, 0.0, 10.0), [60.0, 50.0, 400.0]))
        .collect();
    let (rows, wrecks, row) = (hulls(&list), Rows::default(), bow_bay(PHASE_RETURN, 0.0));
    let turn = v(1.05, 1.05, 1.5);
    let ship = Ship { capability: Capability { a_main: 30.0, a_retro: 30.0, a_rcs_x: 15.0, a_rcs_y: 15.0, rate_max: turn, alpha_max: turn }, radius: RADIUS, ..Ship::default() };
    let all: Vec<i32> = (0..10).collect();
    let (mut out, mut dodged) = (WayOut::default(), 0);
    let start = std::time::Instant::now();
    for k in 0..60_000 {
        let at = v(0.0, 0.0, -1500.0 + (k % 600) as f32);
        let velocity = v(0.0, 0.0, 100.0);
        if k % 6 == 0 {
            dodged += i32::from(met_in(&row, &carrier(Vector3::ZERO), at, 30.0, RADIUS, &hulls_about(&rows, &wrecks, 99, Vector3::ZERO, Vector3::ZERO)));
        }
        let body = Body { now_s: f64::from(k) * DT, position: at, basis: Basis::IDENTITY, velocity };
        dodged += i32::from(out.steer(&Around::hulls(&rows, &all, &[&wrecks], Vector3::ZERO), &body, &ship, &Wish { velocity, all_out: false, alone: true, home: None }).is_some());
    }
    println!("way home: {:.2} us a craft a tick, {dodged} dodged", start.elapsed().as_secs_f64() * 1e6 / 60_000.0);
}

#[test]
fn a_carrier_that_turns_sends_nobody_into_what_lies_ahead_once_it_stops() {
    let rows = beside(v(0.0, 0.0, -1000.0), Vector3::ZERO);
    let wrecks = Rows::default();
    let turning = |spin: f32| Carrier { spin: v(0.0, spin, 0.0), ..carrier(Vector3::ZERO) };
    let met = |c: &Carrier| met_out(&bow_bay(PHASE_LAUNCH, 0.0), c, Vector3::ZERO, RADIUS, &hulls_about(&rows, &wrecks, OWN, Vector3::ZERO, Vector3::ZERO));
    assert!(met(&turning(0.3)), "it would swing past the hull before the fighter is there");
    assert!(met(&turning(0.01)));
}
