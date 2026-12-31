//! Guns that look ahead and aim themselves in a cone round that line, their barrels standing apart.

use super::*;

const CONE_DEG: f64 = 30.0;

// A pair of twin guns 100 m either side of the middle line, their barrels 20 m apart, each aiming itself 30 degrees off the bow; the
// target (body 2) at `at`, the ship's hull there or not.
fn pair(at: Vector3, own: Option<Surface>) -> Run {
    let spec = GunSpec { barrels: 2, ..gun(ROLE_DUAL) };
    let mut run = Run::new(rows_of(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, at, 8.0, 0, 1, LIVE)], own), spec);
    run.mounts = [100.0, -100.0]
        .iter()
        .enumerate()
        .map(|(k, &x)| {
            let mut m = Mount::new(1, 1 + k as i64, v(x, 0.0, 0.0), v(0.0, 0.0, -1.0), v(0.0, 1.0, 0.0), CONE_DEG.to_radians(), false, 0.0, spec);
            m.set_crossing(500.0, 20.0);
            m
        })
        .collect();
    run.owner_of = vec![0; 2];
    run
}

// The point `range` m from the right-hand gun, `off_deg` off the bow's way and `round_deg` round it from starboard.
fn off_the_right_gun(range: f64, off_deg: f64, round_deg: f64) -> Vector3 {
    let (off, round) = (off_deg.to_radians(), round_deg.to_radians());
    let out = range * off.sin();
    v((100.0 + out * round.cos()) as f32, (out * round.sin()) as f32, (-range * off.cos()) as f32)
}

#[test]
fn a_target_dead_ahead_takes_every_barrels_shot_where_the_lines_cross() {
    for range in [900.0f32, 1500.0, 3900.0] {
        let target = v(0.0, 0.0, -range);
        let (shots, _) = pair(target, None).first_shots(60).expect("fires");
        assert_eq!(shots.len(), 4, "both barrels of both guns");
        for s in &shots {
            assert!(miss(s, target) < 0.5, "at {range} m a shot passes {} m off", miss(s, target));
        }
        let mut from: Vec<f32> = shots.iter().map(|s| s.start.x).collect();
        from.sort_by(f32::total_cmp);
        assert_eq!(from, [-110.0, -90.0, 90.0, 110.0], "each from its own muzzle");
    }
}

#[test]
fn it_fires_any_way_round_inside_its_cone_and_never_outside() {
    for round in [0.0, 45.0, 90.0, 180.0, 270.0] {
        for (off, fires) in [(15.0, true), (29.5, true), (30.5, false), (45.0, false), (170.0, false)] {
            let at = off_the_right_gun(3000.0, off, round);
            let mut run = pair(at, None);
            run.mounts.truncate(1);
            run.owner_of.truncate(1);
            let shots = run.first_shots(120).map(|s| s.0).unwrap_or_default();
            assert_eq!(!shots.is_empty(), fires, "{off} deg off, {round} round");
            assert!(shots.iter().all(|s| miss(s, at) < 0.5));
        }
    }
}

#[test]
fn its_own_hull_still_stops_a_shot_inside_the_cone() {
    // The hull's box stands inward and ahead of a gun beside its stern: 28 degrees inward the line cuts it, as far outward it is free.
    for (round, clear) in [(180.0, false), (0.0, true)] {
        let mut run = pair(off_the_right_gun(3000.0, 28.0, round), Some(hull()));
        run.mounts.truncate(1);
        run.owner_of.truncate(1);
        assert_eq!(run.first_shots(120).is_some(), clear, "{round} deg round");
    }
}

#[test]
fn on_the_trigger_it_lays_itself_on_the_selected_target_inside_the_cone_only() {
    for (off, inside) in [(20.0, true), (40.0, false)] {
        let at = off_the_right_gun(3000.0, off, 90.0);
        let mut run = pair(at, None);
        for m in &mut run.mounts {
            m.trigger = Some(OnTrigger { mode: 1, held: false, target: 2, ..OnTrigger::default() });
        }
        (0..60).for_each(|_| assert!(run.tick().0.is_empty(), "not before the trigger"));
        for t in run.mounts.iter_mut().filter_map(|m| m.trigger.as_mut()) {
            t.held = true;
        }
        let (shots, _) = run.first_shots(3).expect("the trigger always fires");
        assert_eq!(shots.len(), 4);
        for s in &shots {
            assert_eq!(miss(s, at) < 0.5, inside, "{off} deg off");
            assert!(inside || s.velocity.z < -1799.0, "outside it, ahead: {:?}", s.velocity);
        }
    }
}
