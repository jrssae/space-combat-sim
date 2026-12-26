use std::f64::consts::PI;

use godot::builtin::Vector3;

use super::*;

// Engines in m/s^2, turn rate and how fast it is gathered in degrees a second (squared).
fn hull(a_main: f64, a_retro: f64, rate_deg: f64, alpha_deg: f64) -> Capability {
    let v = |deg: f64| Vector3::new(1.0, 1.0, 1.0) * deg.to_radians() as f32;
    Capability { a_main, a_retro, a_rcs_x: 1.0, a_rcs_y: 1.0, rate_max: v(rate_deg), alpha_max: v(alpha_deg) }
}

#[test]
fn a_ship_that_begins_its_turn_when_told_stops_in_the_room_it_has() {
    for cap in [hull(5.0, 1.67, 11.9, 3.95), hull(3.52, 1.17, 11.9, 3.62), hull(3.0, 1.2, 9.8, 3.26), hull(14.0, 4.6, 30.0, 50.0)] {
        for mps in [100.0, 150.0] {
            // From far off, nose on the way: the room at which it begins, then the turn at full speed and the burn.
            let mut room = 20_000.0;
            while !brakes_about(&cap, room, mps, 0.0) {
                room -= 1.0;
                assert!(room > 0.0, "it begins");
            }
            let used = mps * turn_time(&cap, PI) + mps * mps / (2.0 * cap.a_main);
            assert!(used < room, "{mps} m/s: {used} of {room} m");
            assert!(used > 0.8 * room, "{mps} m/s: and no sooner than it has to, {used} of {room} m");
        }
    }
}

#[test]
fn the_turn_once_begun_is_carried_through() {
    let cap = hull(5.0, 1.67, 11.9, 3.95);
    let mps = 85.0;
    let mut room = 20_000.0;
    while !brakes_about(&cap, room, mps, 0.0) {
        room -= 1.0;
    }
    // Half way round and beyond it no longer matters that little is left to turn, or that it has slowed down.
    assert!(brakes_about(&cap, room - mps * 9.0, mps, 0.6 * PI));
    assert!(brakes_about(&cap, 400.0, 45.0, PI));
    assert!(brakes_about(&cap, 5.0, 3.0, PI), "to the end: turning back it would slide past");
    assert!(!brakes_about(&cap, 400.0, 5.0, PI), "slow enough to come round and stop on its retros");
}

#[test]
fn a_hull_that_turns_for_minutes_brakes_on_its_retros() {
    let cap = hull(1.04, 0.42, 0.9, 0.29);
    for (room, mps) in [(17_000.0, 116.0), (5_000.0, 60.0), (1_500.0, 40.0)] {
        assert!(!brakes_about(&cap, room, mps, 0.0), "{room} m at {mps} m/s");
    }
}

#[test]
fn the_speed_a_turn_allows_is_the_one_that_uses_up_the_room() {
    let cap = hull(5.0, 1.67, 11.9, 3.95);
    for room in [300.0, 1500.0, 5000.0] {
        for off in [0.0, 1.0, PI] {
            let mps = about_mps(&cap, room, off);
            assert!((ways_to_stop_m(&cap, mps, off).1 - room).abs() < 1e-6 * room);
        }
    }
    assert_eq!(about_mps(&cap, 0.0, 0.0), 0.0);
}
