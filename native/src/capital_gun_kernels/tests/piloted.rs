//! Guns and launchers on their pilot's trigger.

use super::*;

// Puts every mount on the trigger, held or not, with body `target` selected.
fn pull(run: &mut Run, held: bool, target: i64) {
    for m in &mut run.mounts {
        m.trigger = Some(OnTrigger { mode: 1, held, target });
    }
}

#[test]
fn guns_on_the_trigger_fire_only_while_it_is_held_and_parallel_with_no_target() {
    let bodies = [(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(0.0, -30.0, -1500.0), 8.0, 0, 1, LIVE)];
    let mut run = crossing_pair(&bodies, gun(ROLE_DUAL));
    pull(&mut run, false, 2);
    assert!(run.first_shots(120).is_none(), "an enemy dead ahead is the pilot's business");
    pull(&mut run, true, 0);
    let (shots, tick) = run.first_shots(3).expect("fires with nothing selected");
    assert_eq!((shots.len(), tick), (2, 0));
    assert!(shots.iter().all(|s| s.velocity.x == 0.0 && s.velocity.y == 0.0), "parallel to the bow");
    assert!(run.first_shots(118).is_none(), "its cycle holds");
}

#[test]
fn guns_on_the_trigger_cross_at_the_selected_targets_range_friend_or_far_off_the_line() {
    for (at, faction) in [(v(0.0, -30.0, -1500.0), 2), (v(900.0, 400.0, -1500.0), 1)] {
        let mut run = crossing_pair(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, at, 8.0, 0, faction, LIVE)], gun(ROLE_DUAL));
        pull(&mut run, true, 2);
        let (shots, _) = run.first_shots(3).expect("fires");
        for s in &shots {
            assert!(miss(s, v(0.0, -30.0, -1500.0)) < 0.2, "crosses 1500 m ahead of the ship");
        }
    }
    let mut run = crossing_pair(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(0.0, 0.0, 1500.0), 8.0, 0, 1, LIVE)], gun(ROLE_DUAL));
    pull(&mut run, true, 2);
    let (shots, _) = run.first_shots(3).expect("fires");
    assert!(shots.iter().all(|s| s.velocity.x == 0.0), "one astern sets no range");
}

#[test]
fn a_burst_on_the_trigger_fires_out_once_begun() {
    let spec = GunSpec { burst_shots: 3, burst_spacing_s: 0.5, ..gun(ROLE_DUAL) };
    let mut run = crossing_pair(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE)], spec);
    pull(&mut run, true, 0);
    assert_eq!(run.tick().0.len(), 2);
    pull(&mut run, false, 0);
    let rest: usize = (0..200).map(|_| run.tick().0.len()).sum();
    assert_eq!(rest, 4, "the other two shots of each side, and no new burst");
}

#[test]
fn a_gun_with_a_small_swing_leads_the_selected_target_within_it() {
    let axis = v(0.0, 0.0, -1.0);
    let mount = Mount::new(1, 1, v(0.0, 0.0, -200.0), axis, v(0.0, 1.0, 0.0), 3f64.to_radians(), true, 0.0, gun(ROLE_AC));
    for (x, degrees) in [(60.0, 1.72), (800.0, 3.0)] {
        let rows = rows_of(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(x, 0.0, -2200.0), 8.0, 0, 1, LIVE)], None);
        let mut run = Run::with(rows, mount.clone());
        pull(&mut run, false, 2);
        (0..60).for_each(|_| assert!(run.tick().0.is_empty()));
        pull(&mut run, true, 2);
        let (shots, _) = run.first_shots(2).expect("fires on the pilot's word, on the target or not");
        let off = libm::acos(f64::from(dot(normalized(shots[0].velocity), axis))).to_degrees();
        assert!((off - degrees).abs() < 0.05, "{x} m aside: {off} deg off the bow");
    }
}

#[test]
fn a_launcher_on_the_trigger_wants_a_selected_enemy_in_its_arc() {
    let spec = GunSpec { launcher: true, warhead: 1, speed_mps: 350.0, range_m: 6000.0, lifetime_s: 20.0, ..gun(ROLE_AF) };
    let mount = Mount::new(1, 1, Vector3::ZERO, v(0.0, 0.0, -1.0), v(0.0, 1.0, 0.0), 45f64.to_radians(), true, 0.0, spec);
    for (at, faction, selected, fires) in [
        (v(0.0, 0.0, -3000.0), 1, 2, true),
        (v(0.0, 0.0, -3000.0), 1, 0, false),
        (v(0.0, 0.0, -3000.0), 2, 2, false),
        (v(0.0, 0.0, 3000.0), 1, 2, false),
    ] {
        let rows = rows_of(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, at, 8.0, 0, faction, LIVE)], None);
        let mut run = Run::with(rows, mount.clone());
        pull(&mut run, true, selected);
        assert_eq!(run.first_shots(60).is_some(), fires, "{at:?} faction {faction} selected {selected}");
    }
}
