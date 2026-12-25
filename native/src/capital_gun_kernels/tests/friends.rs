// Guns and launchers that hold for a friend in their line, beside the guns' other tests.
use super::*;

const OURS: (i64, Vector3, f64, u8, u32, u32) = (1, Vector3::ZERO, 60.0, 1, 0, LIVE);

fn fighter(body: i64, at: Vector3, faction: u32) -> (i64, Vector3, f64, u8, u32, u32) {
    (body, at, 8.0, 0, faction, LIVE)
}

fn on(mut run: Run) -> Run {
    run.friendly_fire = true;
    run
}

// Our turret's shots over `ticks`, the target of each.
fn targets(run: &mut Run, ticks: usize) -> Vec<i64> {
    (0..ticks).flat_map(|_| run.tick().0).map(|s| s.target).collect()
}

#[test]
fn a_gun_waits_for_a_friend_in_its_line_and_fires_once_it_is_clear() {
    let rows = rows_of(&[OURS, fighter(2, v(0.0, 400.0, -2000.0), 1), fighter(3, v(0.0, 208.0, -1000.0), 0)], None);
    let mut run = on(Run::new(rows, gun(ROLE_DUAL)));
    assert!(targets(&mut run, 120).is_empty());
    let wait = run.mounts[0].wait;
    assert!(wait.held > 100 && wait.engaged == 120 && wait.longest as i64 == wait.held, "{wait:?}");
    assert_eq!(run.mounts[0].target, 2, "there is no other, so it stays on it");
    run.rows.positions[2] = v(60.0, 208.0, -1000.0);
    assert_eq!(targets(&mut run, 2), [2], "at once");
}

#[test]
fn nothing_waits_with_friendly_fire_off() {
    let rows = rows_of(&[OURS, fighter(2, v(0.0, 400.0, -2000.0), 1), fighter(3, v(0.0, 208.0, -1000.0), 0)], None);
    let mut run = Run::new(rows, gun(ROLE_DUAL));
    assert_eq!(targets(&mut run, 60).len(), 1);
    assert_eq!(run.mounts[0].wait.held, 0);
}

#[test]
fn a_friend_past_a_small_target_counts_only_where_a_miss_soon_reaches_it() {
    let past = |z: f32| {
        let rows = rows_of(&[OURS, fighter(2, v(0.0, 15.0, -2000.0), 1), fighter(3, v(0.0, 15.0, z), 0)], None);
        targets(&mut on(Run::new(rows, gun(ROLE_DUAL))), 60).len()
    };
    assert_eq!(past(-2200.0), 0);
    assert_eq!(past(-2500.0), 1);
}

#[test]
fn a_bolt_its_spread_would_throw_at_a_friend_is_held_and_the_next_is_not() {
    // The friend stands 40 m off the line at 1 500 m; the spread throws up to 39 m there.
    let spec = GunSpec { spread_rad: 1.5f64.to_radians(), cycle_s: 0.05, ..gun(ROLE_DUAL) };
    let rows = rows_of(&[OURS, fighter(2, v(0.0, 15.0, -2000.0), 1), fighter(3, v(40.0, 15.0, -1500.0), 0)], None);
    let mut run = on(Run::new(rows, spec));
    let mut near = 0;
    let mut fired = 0;
    for _ in 0..600 {
        for s in run.tick().0 {
            fired += 1;
            let at = add(s.start, scale(s.velocity, (1500.0 + s.start.z as f64) as f32 / -s.velocity.z));
            near += usize::from(length(sub(at, v(40.0, 15.0, -1500.0))) < 12.0);
        }
    }
    assert!(fired > 100 && run.mounts[0].wait.held > 5, "{fired} fired, {:?}", run.mounts[0].wait);
    assert_eq!(near, 0);
}

#[test]
fn a_blocked_gun_takes_another_target_and_comes_back_once_the_line_is_clear() {
    // An anti-capital gun ordered onto the first capital, a friend in that line; the second is clear.
    let capital = |body, at| (body, at, 200.0, 1, 1, LIVE);
    let rows = rows_of(
        &[OURS, capital(2, v(0.0, 400.0, -2000.0)), capital(4, v(2500.0, 400.0, 0.0)), fighter(3, v(0.0, 208.0, -1000.0), 0)],
        None,
    );
    let mut run = on(Run::new(rows, gun(ROLE_AC)));
    run.owners[0].order = 2;
    let first = targets(&mut run, 900);
    assert!(first.len() >= 5 && first.iter().all(|&t| t == 4), "{first:?}");
    assert!(run.mounts[0].wait.longest < 30, "{:?}", run.mounts[0].wait);
    run.rows.positions[3] = v(0.0, 3000.0, 0.0);
    targets(&mut run, WARY_TICKS as usize + 60);
    assert!(targets(&mut run, 240).iter().all(|&t| t == 2), "back on its order");
}

#[test]
fn a_blocked_gun_never_leaves_a_live_target_for_a_hulk() {
    let hulk = (4, v(2500.0, 400.0, 0.0), 200.0, 1, 1, LIVE | FLAG_HULK);
    let rows = rows_of(&[OURS, fighter(2, v(0.0, 400.0, -2000.0), 1), hulk, fighter(3, v(0.0, 208.0, -1000.0), 0)], None);
    let mut run = on(Run::new(rows, gun(ROLE_DUAL)));
    assert!(targets(&mut run, 300).is_empty());
    assert_eq!(run.mounts[0].target, 2);
}

#[test]
fn a_mount_on_the_trigger_fires_whoever_is_in_the_way() {
    let ahead = |spec| Mount::new(1, 1, v(0.0, 0.0, -210.0), v(0.0, 0.0, -1.0), v(0.0, 1.0, 0.0), 0.0, true, 5.0, spec);
    for spec in [gun(ROLE_DUAL), launcher(ROLE_DUAL)] {
        let mut run = on(Run::with(rows_of(&[OURS, fighter(3, v(0.0, 0.0, -1500.0), 0)], None), ahead(spec)));
        run.mounts[0].trigger = OnTrigger::in_mode(1);
        run.mounts[0].trigger.as_mut().unwrap().pull(1, 0, [0.0; 3]);
        assert_eq!(targets(&mut run, 2).len(), 1);
        assert_eq!(run.mounts[0].wait, Wait::default());
    }
}

#[test]
fn a_gun_holds_for_a_friendly_capital_and_turns_to_the_target_beside_it() {
    let ally = (3, v(0.0, 208.0, -1000.0), 60.0, 1, 0, LIVE);
    let mut run = on(Run::new(rows_of(&[OURS, fighter(2, v(0.0, 400.0, -2000.0), 1), ally], None), gun(ROLE_DUAL)));
    assert!(targets(&mut run, 120).is_empty());
    let other = fighter(4, v(1500.0, 400.0, 0.0), 1);
    let mut run = on(Run::new(rows_of(&[OURS, fighter(2, v(0.0, 400.0, -2000.0), 1), ally, other], None), gun(ROLE_DUAL)));
    let taken = targets(&mut run, 300);
    assert!(!taken.is_empty() && taken.iter().all(|&t| t == 4), "{taken:?}");
}

// A launcher in the ship's back, its cell facing up, a fighter 2 km ahead of it, and `friend`.
fn cell(friend: (i64, Vector3, f64, u8, u32, u32)) -> Run {
    let up = Mount::new(1, 1, v(0.0, 10.0, 0.0), v(0.0, 1.0, 0.0), v(0.0, 0.0, -1.0), std::f64::consts::PI, true, 5.0, launcher(ROLE_DUAL));
    on(Run::with(rows_of(&[OURS, fighter(2, v(0.0, 15.0, -2000.0), 1), friend], None), up))
}

#[test]
fn a_launch_waits_for_a_friend_on_its_way_and_goes_once_it_is_clear() {
    // Up and ahead at first, then on to the target.
    for in_the_way in [fighter(3, v(0.0, 180.0, -170.0), 0), fighter(3, v(0.0, 150.0, -1300.0), 0), (3, v(0.0, 150.0, -1300.0), 60.0, 1, 0, LIVE)] {
        let mut run = cell(in_the_way);
        assert!(targets(&mut run, 120).is_empty(), "{:?}", in_the_way.1);
        run.rows.positions[2] = v(300.0, 0.0, 0.0);
        assert_eq!(targets(&mut run, 2), [2], "at once");
    }
    for clear in [v(0.0, 180.0, 170.0), v(0.0, -100.0, -1000.0), v(0.0, 15.0, -2100.0)] {
        assert_eq!(targets(&mut cell(fighter(3, clear, 0)), 30).len(), 1, "{clear:?}");
    }
}

#[test]
fn a_held_launcher_takes_another_target() {
    let mut run = cell(fighter(3, v(0.0, 150.0, -1300.0), 0));
    run.rows = rows_of(&[OURS, fighter(2, v(0.0, 15.0, -2000.0), 1), fighter(3, v(0.0, 150.0, -1300.0), 0), fighter(4, v(2500.0, 15.0, 0.0), 1)], None);
    assert_eq!(targets(&mut run, 60), [4]);
}

#[test]
fn a_locked_gun_whose_shots_cross_waits_too() {
    let mut m = Mount::new(1, 1, v(20.0, 0.0, -210.0), v(0.0, 0.0, -1.0), v(0.0, 1.0, 0.0), 10f64.to_radians(), true, 5.0, gun(ROLE_AC));
    m.set_crossing(300.0, 0.0);
    let target = (2, v(0.0, 0.0, -2000.0), 200.0, 1, 1, LIVE);
    let mut run = on(Run::with(rows_of(&[OURS, target, fighter(3, v(10.0, 0.0, -1100.0), 0)], None), m));
    assert!(targets(&mut run, 60).is_empty());
    run.rows.positions[2].y = 100.0;
    assert_eq!(targets(&mut run, 2), [2]);
}
