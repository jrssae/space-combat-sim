//! A housing that turns with two lasers, a launcher of missiles that leave astern, and one of rockets that cannot steer (`gun_house`).

use super::*;
use crate::capital_gun_arcs::Arc as Swing;
use crate::capital_gun_kernels::one_by_one::{Magazine, Tubes};
use crate::gun_house::{House, Perch};
use crate::weapon_kernels::angle_to;

const PIN: Vector3 = Vector3::new(0.0, 8.0, 0.0);
const MUZZLES: [Vector3; 2] = [Vector3::new(-4.0, 0.0, -42.0), Vector3::new(4.0, 0.0, -56.0)];

fn missiles() -> GunSpec {
    GunSpec { cycle_s: 1e6, speed_up: Some(SpeedUp { from_mps: 50.0, over_s: 6.0, turn_rad_s: 1.2, straight_m: 60.0 }), ..launcher(ROLE_DUAL) }
}

fn rockets() -> GunSpec {
    GunSpec { cycle_s: 1e6, speed_mps: 500.0, turn_rad_s: 0.0, ..launcher(ROLE_DUAL) }
}

// The ship (body 1) with its housing last in the list, as GDScript joins them, and a hostile capital (body 2) at `at`.
fn platform(at: Vector3, on_it: &[(GunSpec, Vector3)]) -> Run {
    let seat = v(5.0, 0.0, 2.0);
    let mut run = Run::new(rows_of(&[(1, Vector3::ZERO, 60.0, KIND_CAPITAL, 0, LIVE), (2, at, 100.0, KIND_CAPITAL, 1, LIVE)], None), gun(ROLE_AF));
    run.mounts.clear();
    let count = on_it.len();
    for (k, &(spec, way)) in on_it.iter().enumerate() {
        let mut m = Mount::new(1, k as i64 + 1, seat, way, v(0.0, 1.0, 0.0), std::f64::consts::PI, true, 0.0, spec);
        m.tubes = Some(Tubes::new(3, k));
        m.apart_s = 1.0;
        m.perch = Some(Perch { house: (count - k) as isize, cells: (0..3).map(|c| v(c as f32, 0.0, 20.0 * way.z)).collect(), way });
        run.owners[0].magazines.push(Magazine { left: 3, full: 3 });
        run.mounts.push(m);
    }
    let still = GunSpec { range_m: 0.0, traverse_rad_s: 0.26, elevation_rad_s: 0.14, ..gun(ROLE_AC) };
    let mut house = Mount::new(1, 9, seat, v(0.0, 1.0, 0.0), v(0.0, 0.0, -1.0), 98f64.to_radians(), false, 0.0, still);
    house.arc = Some(Swing::new(std::f64::consts::PI, 8f64.to_radians(), 0.0));
    house.elevation = 0.0;
    house.battery = Battery::with(PIN, &MUZZLES, 1.0);
    house.house = Some(House::new(&MUZZLES));
    run.mounts.push(house);
    run.owner_of = vec![0; count + 1];
    run
}

fn astern() -> Vector3 {
    v(0.0, 0.0, 1.0)
}

fn ahead() -> Vector3 {
    v(0.0, 0.0, -1.0)
}

fn lead(run: &mut Run, target: i64) {
    let house = run.mounts.last_mut().and_then(|m| m.house.as_mut()).expect("a housing");
    house.leads.fill(target);
}

#[test]
fn both_its_lines_meet_on_what_its_beams_want() {
    for at in [v(3000.0, 100.0, 400.0), v(-500.0, -40.0, 700.0), v(0.0, 8.0, 5000.0)] {
        let mut run = platform(at, &[]);
        lead(&mut run, 2);
        for _ in 0..900 {
            assert!(run.tick().0.is_empty(), "it has no weapon of its own");
        }
        let house = run.mounts.last().unwrap();
        for k in 0..2 {
            let (from, way) = house.house_line(k).unwrap();
            let to = normalized(sub(at, from));
            assert!(f64::from(angle_to(way, to)) < 1e-3, "{at}: beam {k} points {way} for {to}");
        }
        assert!(house.house_line(2).is_none());
    }
}

#[test]
fn it_stays_on_a_fighter_that_flies_by() {
    let mut run = platform(v(1700.0, 1000.0, -2000.0), &[]);
    run.mounts[0].arc = Some(Swing::new(std::f64::consts::PI, 60f64.to_radians(), 0.0));
    // It tilts far before the axis it turns about, as the Drakh carrier's pods do.
    run.mounts[0].battery = Battery::with(v(0.0, -6.0, -152.0), &MUZZLES, 1.0);
    run.rows.velocities[1] = v(0.0, 0.0, 150.0);
    lead(&mut run, 2);
    let mut worst = 0.0_f64;
    for tick in 0..1500 {
        let (from, way) = run.mounts[0].house_line(0).unwrap();
        if tick > 600 {
            worst = worst.max(angle_to(way, normalized(sub(run.rows.positions[1], from))).into());
        }
        run.tick();
        run.rows.positions[1].z += 150.0 * DT as f32;
    }
    assert!(worst < 0.2f64.to_radians(), "{} deg off", worst.to_degrees());
}

#[test]
fn it_turns_no_faster_than_it_can_and_goes_back_to_rest() {
    let mut run = platform(v(4000.0, 0.0, 0.0), &[]);
    lead(&mut run, 2);
    for _ in 0..60 {
        run.tick();
    }
    let azimuth = run.mounts[0].azimuth.abs();
    assert!((azimuth - 0.26).abs() < 0.01, "a second's turn: {azimuth}");
    lead(&mut run, 0);
    for _ in 0..1200 {
        run.tick();
    }
    assert!(run.mounts[0].azimuth.abs() < 1e-6);
}

#[test]
fn a_target_beyond_its_tilt_leaves_it_at_the_end_of_its_tilt() {
    let mut run = platform(v(0.0, 3000.0, -3000.0), &[]);
    run.owners[0].order = 2; // with no beam that wants anything, its ship's target
    for _ in 0..600 {
        run.tick();
    }
    assert!((run.mounts[0].elevation - 8f64.to_radians()).abs() < 1e-6);
}

#[test]
fn missiles_leave_astern_one_cell_after_the_other_wherever_it_points() {
    let at = v(4000.0, 0.0, 0.0);
    let mut run = platform(at, &[(missiles(), astern())]);
    lead(&mut run, 2);
    let mut shots = Vec::new();
    for _ in 0..600 {
        shots.extend(run.tick().0);
    }
    assert_eq!(shots.len(), 3, "its magazine and no more");
    // The first leaves at once, straight ahead's other way; by the last the housing points at the target, so it leaves away from it.
    assert!(shots[0].velocity.z > 49.0, "{}", shots[0].velocity);
    assert!((f64::from(length(shots[2].velocity)) - 50.0).abs() < 0.01, "slow at the start");
    let back = normalized(shots[2].velocity);
    let house = run.mounts.last().unwrap();
    assert!((f64::from(house.azimuth) - 0.0).abs() > 0.4 && back.z > -0.9, "{back}");
    let first = shots[0].start;
    assert!((first.z - (2.0 + 20.0 + CELL_CLEAR_M as f32)).abs() < 0.2 && (first.y - 8.0).abs() < 0.01, "{first}: from its cell");
}

#[test]
fn a_missile_that_left_astern_comes_about_and_flies_at_the_target() {
    let at = v(0.0, 0.0, -4000.0);
    let mut run = platform(at, &[(missiles(), astern())]);
    let (shots, _) = run.first_shots(60).expect("a missile");
    let spec = missiles();
    let (mut way, mut age_s, mut place) = (normalized(shots[0].velocity), 0.0, shots[0].start);
    let mut back_m = 0.0_f32;
    while age_s < 20.0 && f64::from(length(sub(at, place))) > 100.0 {
        way = crate::weapon_kernels::turned_toward(way, normalized(sub(at, place)), spec.pace().turn_at(age_s) * DT);
        place = add(place, scale(way, (spec.pace().speed_at(age_s) * DT) as f32));
        back_m = back_m.max(place.z);
        age_s += DT;
    }
    assert!(f64::from(length(sub(at, place))) <= 101.0, "{place} after {age_s} s");
    assert!(back_m > 45.0 && back_m < 250.0, "it swings round {back_m} m behind the platform");
}

#[test]
fn rockets_wait_until_it_points_near_enough_and_fly_straight_at_the_lead() {
    let at = v(2000.0, 0.0, 0.0);
    let mut run = platform(at, &[(rockets(), ahead())]);
    run.rows.velocities[1] = v(0.0, 0.0, 40.0);
    let (shots, tick) = run.first_shots(900).expect("a rocket");
    let turned = f64::from(tick as u32) * DT * 0.26;
    assert!((1.2..1.7).contains(&turned), "after turning {turned} rad");
    let s = &shots[0];
    // Where the two are when the rocket gets there.
    let t = f64::from(length(sub(at, s.start))) / 500.0;
    let there = add(at, scale(v(0.0, 0.0, 40.0), t as f32));
    let hit = add(s.start, scale(s.velocity, t as f32));
    assert!(f64::from(length(sub(there, hit))) < 25.0, "{hit} for {there}");
}

#[test]
fn rockets_fly_at_the_part_of_a_long_ship_the_housing_is_laid_on() {
    let part = v(0.0, 0.0, 700.0); // far enough along it that a rocket at its middle would never leave its rail
    let mut run = platform(v(2000.0, 0.0, 0.0), &[(rockets(), ahead())]);
    lead(&mut run, 2);
    (run.owners[0].order, run.owners[0].order_aim) = (2, Some(part));
    let (shots, _) = run.first_shots(900).expect("a rocket");
    let to = sub(add(v(2000.0, 0.0, 0.0), part), shots[0].start);
    assert!(f64::from(angle_to(shots[0].velocity, to)) < 1e-3, "{}", shots[0].velocity);
}

#[test]
fn a_ship_without_a_row_or_a_lost_mount_holds_its_state() {
    let mut run = platform(v(4000.0, 0.0, 0.0), &[(missiles(), astern())]);
    lead(&mut run, 2);
    run.mounts[1].works = false;
    let was = run.mounts.clone();
    run.tick();
    assert_eq!(run.mounts[1].azimuth, was[1].azimuth);
    run.mounts[1].works = true;
    run.rows.body_ids[0] = 77;
    run.tick();
    assert_eq!(run.mounts[1].azimuth, was[1].azimuth);
}
