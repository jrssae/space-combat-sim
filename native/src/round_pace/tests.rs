use super::*;
use crate::v3::sub;

// The torpedo: 50 to 250 m/s in 6 s.
const TORPEDO: Pace = Pace { launch_mps: 50.0, top_mps: 250.0, over_s: 6.0, launch_turn_rad_s: 0.4, turn_rad_s: 0.15 };
const STEADY: Pace = Pace { launch_mps: 350.0, top_mps: 350.0, over_s: 0.0, launch_turn_rad_s: 0.6, turn_rad_s: 0.6 };

#[test]
fn a_torpedo_gains_speed_evenly_and_loses_its_sharp_turn_with_it() {
    assert_eq!([0.0, 3.0, 6.0, 40.0].map(|t| TORPEDO.speed_at(t)), [50.0, 150.0, 250.0, 250.0]);
    assert!((TORPEDO.turn_at(0.0) - 0.4).abs() < 1e-12 && (TORPEDO.turn_at(3.0) - 0.275).abs() < 1e-12);
    assert!((TORPEDO.turn_at(9.0) - 0.15).abs() < 1e-12);
    assert_eq!([0.0, 5.0].map(|t| STEADY.speed_at(t)), [350.0, 350.0]);
}

#[test]
fn the_way_flown_and_the_time_it_takes_agree() {
    let mut way = 0.0;
    for k in 0..4300 {
        way += TORPEDO.speed_at(0.01 * (f64::from(k) + 0.5)) * 0.01;
    }
    assert!((TORPEDO.flown_m(43.0) - way).abs() < 0.01 && way > 10_000.0, "{way} m in its life");
    for (age, t) in [(0.0, 2.0), (0.0, 20.0), (4.0, 1.0), (4.0, 9.0), (8.0, 3.0)] {
        let way = TORPEDO.flown_m(age + t) - TORPEDO.flown_m(age);
        assert!((TORPEDO.time_for(way, age) - t).abs() < 1e-9, "{t} s from {age} s on");
    }
    assert_eq!(STEADY.time_for(700.0, 0.0), 2.0);
}

#[test]
fn its_lead_meets_a_crossing_target_near_and_far() {
    let (own, target) = (Vector3::new(30.0, 0.0, -80.0), Vector3::new(40.0, 25.0, -60.0));
    for (range, age) in [(400.0, 0.0), (900.0, 2.0), (4000.0, 0.0), (4000.0, 7.0)] {
        let to = Vector3::new(0.0, 0.0, -range);
        let lead = TORPEDO.lead(Vector3::ZERO, own, to, target, age, 43.0);
        assert!(lead.ok);
        let way = TORPEDO.flown_m(age + lead.t) - TORPEDO.flown_m(age);
        let there = add(scale(own, lead.t as f32), scale(lead.aim_dir, way as f32));
        let miss = f64::from(length(sub(there, add(to, scale(target, lead.t as f32)))));
        assert!(miss < 1.0, "{range} m off, {age} s old: {miss} m");
    }
}

fn round_in_flight(left_s: f64) -> Bolts {
    let mut bolts = Bolts::default();
    bolts.insert_owned(-1, Vector3::ZERO, Vector3::new(0.0, 0.0, -80.0), 0, 1, 3, 3.0, 150.0, [1.0; 4], 0, 43.0, 0);
    bolts.thrusts.push(Thrust { bolt: -1, accel: Vector3::new(0.0, 0.0, -30.0), left_s });
    bolts
}

#[test]
fn a_pulse_is_led_to_where_a_round_speeding_up_will_be() {
    let bolts = round_in_flight(2.0);
    for (from, wait) in [(Vector3::new(600.0, 0.0, -200.0), 0.0), (Vector3::new(200.0, 1200.0, 0.0), 0.5)] {
        let lead = lead_on(&bolts, 0, from, Vector3::ZERO, wait, 400.0, 5.0);
        assert!(lead.ok);
        // Flown out in small steps: 30 m/s more each second for 2 s, then steady.
        let (mut z, mut v, mut t) = (0.0, -80.0, 0.0);
        while t < wait + lead.t {
            v -= if t < 2.0 { 0.03 } else { 0.0 };
            z += v * 0.001;
            t += 0.001;
        }
        let pulse = add(from, scale(lead.aim_dir, (400.0 * lead.t) as f32));
        let miss = f64::from(length(sub(pulse, Vector3::new(0.0, 0.0, z as f32))));
        assert!(miss < 1.0, "{miss} m");
    }
    let mut steady = bolts.clone();
    steady.thrusts.clear();
    let from = Vector3::new(600.0, 0.0, -200.0);
    let plain = solve(from, Vector3::ZERO, Vector3::ZERO, steady.velocities[0], 400.0, 5.0);
    assert_eq!(lead_on(&steady, 0, from, Vector3::ZERO, 0.0, 400.0, 5.0).aim_dir, plain.aim_dir, "any other shot as before");
}

#[test]
fn a_round_speeding_up_arrives_sooner_than_its_speed_now_says() {
    let bolts = round_in_flight(2.0);
    assert!((time_for(&bolts, 0, 220.0) - 2.0).abs() < 1e-9, "80 and 60 more");
    assert!((time_for(&bolts, 0, 360.0) - 3.0).abs() < 1e-9);
    assert!((f64::from(length(mean_velocity(&bolts, 0, 3.0))) - 120.0).abs() < 1e-3);
    assert!((time_along(&bolts, 0, 220.0 / 360.0, 3.0) - 2.0).abs() < 1e-6);
}
