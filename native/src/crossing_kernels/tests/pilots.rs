//! Where a pilot's shots cross, tick by tick.

use super::super::pilots::*;
use godot::builtin::Vector3;

const DT: f64 = 1.0 / 60.0;
const BOLT: Flown = Flown { speed_mps: 1800.0, lifetime_s: 4.0, from_m: 0.0 };

fn ahead(body: i64, z: f32, away_mps: f32) -> Option<Aimed> {
    Some(Aimed { body, to: Vector3::new(0.0, 0.0, -z), velocity: Vector3::new(0.0, 0.0, -away_mps) })
}

fn settled(aimed: Option<Aimed>, flown: Option<Flown>) -> PilotsCrossing {
    let mut p = PilotsCrossing::default();
    (0..120).for_each(|_| _ = p.step(aimed, flown, DT));
    p
}

#[test]
fn it_is_where_the_target_is_when_the_shot_arrives_and_for_a_beam_where_it_is() {
    for (away, wanted) in [(300.0, 4200.0), (0.0, 3500.0), (-300.0, 3000.0)] {
        let at = settled(ahead(2, 3500.0, away), Some(BOLT)).crosses_m().expect("crosses");
        assert!((at - wanted).abs() < 0.1, "{away} m/s: {at} m");
        let beam = settled(ahead(2, 3500.0, away), None).crosses_m().expect("crosses");
        assert!((beam - 3500.0).abs() < 0.1, "a beam is there at once: {beam} m");
    }
    let gun_ahead = settled(ahead(2, 3500.0, 300.0), Some(Flown { from_m: 500.0, ..BOLT })).crosses_m().expect("crosses");
    assert!((gun_ahead - 4100.0).abs() < 0.1, "a muzzle at the bow is nearer: {gun_ahead} m");
    let too_fast = settled(ahead(2, 3500.0, 2500.0), Some(BOLT)).crosses_m().expect("crosses");
    assert!((too_fast - 13500.0).abs() < 1.0, "one it cannot catch: the end of the shot's life, {too_fast} m");
}

#[test]
fn it_follows_a_fleeing_target_exactly() {
    let mut p = settled(ahead(2, 1000.0, 300.0), Some(BOLT));
    for k in 1..600 {
        let now = 1000.0 + 300.0 * k as f32 / 60.0;
        let at = p.step(ahead(2, now, 300.0), Some(BOLT), DT).expect("crosses");
        assert!((at - f64::from(now) * 1.2).abs() < 0.1, "{now} m away: {at} m");
    }
}

#[test]
fn nothing_jumps_when_a_target_is_taken_lost_changed_or_turns_about() {
    let mut p = PilotsCrossing::default();
    let (mut last, mut last_sight) = (0.0, p.sight());
    for k in 0..480 {
        let aimed = match k {
            0..60 => ahead(2, 3500.0, 300.0),
            60..120 => ahead(2, 3500.0, -300.0), // about, at once
            120..180 => ahead(3, 900.0, 0.0),
            180..240 => None,
            240..245 => ahead(2, 3500.0, 0.0), // taken and lost before the lines are there
            245..250 => None,
            _ => ahead(4, 1500.0, 0.0),
        };
        // A bend of the lines this small moves a shot from 324 m off the middle by under 0.1 degree of its way a tick.
        let bend = p.step(aimed, Some(BOLT), DT).map_or(0.0, |m| 1.0 / m);
        assert!(f64::abs(bend - last) < 1.2e-4, "tick {k}: from {last} to {bend}");
        let sight = p.sight();
        assert!((sight.1 - last_sight.1).abs() < 0.06, "tick {k}: the sight slides, {last_sight:?} to {sight:?}");
        (last, last_sight) = (bend, sight);
    }
    assert!((p.crosses_m().expect("crosses") - 1500.0).abs() < 0.1);
    (0..60).for_each(|_| _ = p.step(None, Some(BOLT), DT));
    assert_eq!((p.crosses_m(), p.sight()), (None, (0.0, 0.0)), "parallel again");
}

#[test]
fn a_trembling_speed_hardly_moves_it() {
    let mut p = settled(ahead(2, 3500.0, 0.0), Some(BOLT));
    for k in 0..240 {
        let at = p.step(ahead(2, 3500.0, if k % 2 == 0 { 40.0 } else { -40.0 }), Some(BOLT), DT).expect("crosses");
        assert!((at - 3500.0).abs() < 5.0, "tick {k}: {at} m, not the 80 m the speed alone would throw it");
    }
}

#[test]
fn every_line_goes_through_the_point_up_and_down_too_and_parallel_without_one() {
    for muzzle in [Vector3::new(110.0, 72.0, -300.0), Vector3::new(-110.0, -69.0, 40.0), Vector3::new(0.0, 0.0, -500.0)] {
        assert_eq!(super::super::toward(muzzle, None), Vector3::new(0.0, 0.0, -1.0));
        assert_eq!(super::super::toward(muzzle, Some(f64::from(-muzzle.z) - 1.0)), Vector3::new(0.0, 0.0, -1.0), "a point behind the muzzle");
        let way = super::super::toward(muzzle, Some(1000.0));
        let t = (-1000.0 - muzzle.z) / way.z;
        assert!((muzzle.x + way.x * t).abs() < 1e-3 && (muzzle.y + way.y * t).abs() < 1e-3, "{muzzle:?}");
    }
}
