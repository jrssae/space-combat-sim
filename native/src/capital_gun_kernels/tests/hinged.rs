//! Guns on a hinge: they tilt by themselves and their ship's helm turns them round.

use super::*;
use crate::capital_gun_arcs::Arc as Swing;

const ELEVATION: f64 = 8.0;

// A gun hinged 40 m up and 200 m ahead on a ship at the origin, tilting from 5 degrees below level to 40 above, resting 12 above; the
// target (body 2) 2 km away, `aside` degrees off the bow and `up` above the gun.
fn cannon(aside: f64, up: f64) -> Run {
    let spec = GunSpec { elevation_rad_s: ELEVATION.to_radians(), ..gun(ROLE_DUAL) };
    let at = v(0.0, 40.0, -200.0);
    let mut mount = Mount::new(1, 1, at, v(0.0, 1.0, 0.0), v(0.0, 0.0, -1.0), 95f64.to_radians(), true, 50.0, spec);
    let mut swing = Swing::new(0.0, 40f64.to_radians(), 0.0);
    swing.rest_tilt = 12f64.to_radians();
    mount.elevation = swing.rest_tilt;
    mount.arc = Some(swing);
    let (a, e) = (aside.to_radians(), up.to_radians());
    let way = v((a.sin() * e.cos()) as f32, e.sin() as f32, (-a.cos() * e.cos()) as f32);
    let target = add(at, scale(way, 2000.0));
    Run::with(rows_of(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, target, 8.0, 0, 1, LIVE)], None), mount)
}

fn climb(shot: &Shot) -> f64 {
    let d = normalized(shot.velocity);
    f64::from(d.y).asin().to_degrees()
}

#[test]
fn a_hinged_gun_tilts_onto_what_lies_ahead_and_fires_down_its_barrels() {
    for up in [-4.5, 0.0, 25.0, 39.5] {
        let mut run = cannon(0.0, up);
        let (shots, tick) = run.first_shots(600).unwrap_or_else(|| panic!("fires at {up} degrees"));
        assert!((climb(&shots[0]) - up).abs() < 0.3, "{up}: {}", climb(&shots[0]));
        assert_eq!(shots[0].velocity.x, 0.0, "it never turns");
        let needed = (up - 12.0).abs() / ELEVATION - 0.5;
        assert!(tick as f64 * DT > needed, "{up}: it takes its time to tilt");
    }
}

#[test]
fn a_hinged_gun_holds_what_its_helm_can_bring_onto_its_line_and_waits() {
    for (aside, up) in [(15.0, 5.0), (0.0, -20.0), (-20.0, 30.0), (0.0, 60.0)] {
        let mut run = cannon(aside, up);
        assert!(run.first_shots(400).is_none(), "{aside} aside, {up} up is off its line");
        assert_eq!(run.mounts[0].target, 2, "{aside} aside, {up} up: held for the helm");
        assert_eq!(run.mounts[0].azimuth, 0.0);
    }
    for (aside, up) in [(35.0, 0.0), (180.0, 0.0), (0.0, 80.0)] {
        let mut run = cannon(aside, up);
        assert!(run.first_shots(60).is_none());
        assert_eq!(run.mounts[0].target, 0, "{aside} aside, {up} up is left to other guns");
    }
}

#[test]
fn a_hinged_gun_fires_once_its_ship_has_turned() {
    let mut run = cannon(15.0, 5.0);
    assert!(run.first_shots(200).is_none());
    run.rows.positions[1] = v(0.0, 40.0 + 174.0, -200.0 - 1990.0);
    assert!(run.first_shots(200).is_some());
}

#[test]
fn a_hinged_gun_goes_back_to_its_rest_when_nothing_is_left() {
    let mut run = cannon(0.0, 30.0);
    run.first_shots(600).expect("fires");
    run.rows.positions[1] = v(0.0, 0.0, 9000.0);
    (0..600).for_each(|_| drop(run.tick()));
    assert!((run.mounts[0].elevation.to_degrees() - 12.0).abs() < 1e-6);
}

#[test]
fn a_hinged_gun_on_the_trigger_fires_level_or_through_the_point_ahead() {
    let mut run = cannon(0.0, 25.0);
    let pull = |run: &mut Run, held: bool, target: i64| run.mounts[0].trigger = Some(OnTrigger { mode: 1, held, target, ..OnTrigger::default() });
    pull(&mut run, false, 0);
    (0..200).for_each(|_| assert!(run.tick().0.is_empty()));
    pull(&mut run, true, 0);
    assert!(climb(&run.first_shots(3).expect("fires").0[0]).abs() < 1e-3, "parallel to the bow with none selected");
    pull(&mut run, false, 2);
    (0..400).for_each(|_| assert!(run.tick().0.is_empty()));
    pull(&mut run, true, 2);
    let away = length(run.rows.positions[1]);
    let (shots, _) = run.first_shots(3).expect("fires");
    assert!(miss(&shots[0], v(0.0, 0.0, -away)) < 0.2, "{:?}", shots[0]);
    assert!(climb(&shots[0]) < 0.0, "down from its place over the bow's line");
    let barrel = run.mounts[0].elevation.to_degrees();
    assert!((barrel - climb(&shots[0])).abs() < 0.1, "its barrel points there: {barrel}");
}
