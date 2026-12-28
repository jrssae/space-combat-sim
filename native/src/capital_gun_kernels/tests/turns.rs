//! Guns that take turns, near and on the trigger.

use super::*;

// Four guns that take turns, side by side on the trigger, each with a 2 s cycle.
fn battery() -> Run {
    let rows = rows_of(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE)], None);
    let mount = |k: i64| {
        let mut m = Mount::new(1, k, v(10.0 * k as f32, 10.0, 0.0), v(0.0, 0.0, -1.0), v(0.0, 1.0, 0.0), 0.02, true, 5.0, gun(ROLE_AC));
        m.takes_turns = true;
        m.trigger = OnTrigger::in_mode(1);
        m
    };
    let mut run = Run::with(rows, mount(1));
    for k in 2..5 {
        run.mounts.push(mount(k));
        run.owner_of.push(0);
    }
    run
}

fn hold(run: &mut Run, held: bool) {
    for t in run.mounts.iter_mut().filter_map(|m| m.trigger.as_mut()) {
        t.held = held;
    }
}

// The ticks and mounts of the shots of the next `ticks`.
fn shots(run: &mut Run, ticks: i64) -> Vec<(i64, u32)> {
    let mut out = Vec::new();
    for _ in 0..ticks {
        let t = run.tick;
        out.extend(run.tick().0.iter().map(|s| (t, s.mount)));
    }
    out
}

fn gaps(shots: &[(i64, u32)]) -> Vec<i64> {
    shots.windows(2).map(|w| w[1].0 - w[0].0).collect()
}

#[test]
fn one_after_the_other_spread_over_one_guns_cycle() {
    let mut run = battery();
    hold(&mut run, true);
    let fired = shots(&mut run, 480);
    assert_eq!(fired.iter().map(|s| s.1).collect::<Vec<_>>()[..8], [0, 1, 2, 3, 0, 1, 2, 3]);
    assert!(gaps(&fired).iter().all(|&g| (30..=31).contains(&g)), "a quarter of 2 s apart: {:?}", gaps(&fired));
}

#[test]
fn a_tap_takes_the_gun_that_has_waited_longest_and_pulling_again_is_no_faster() {
    let mut run = battery();
    let mut fired = Vec::new();
    for _ in 0..8 {
        hold(&mut run, true);
        fired.extend(shots(&mut run, 1));
        hold(&mut run, false);
        fired.extend(shots(&mut run, 9));
    }
    assert!(gaps(&fired).iter().all(|&g| g >= 30), "{:?}", gaps(&fired));
    hold(&mut run, false);
    shots(&mut run, 240);
    let mut slow = Vec::new();
    let next = |run: &Run| (0..4).min_by(|&a, &b| run.mounts[a].ready_at.total_cmp(&run.mounts[b].ready_at)).unwrap() as u32;
    for _ in 0..4 {
        let want = next(&run);
        hold(&mut run, true);
        let one = shots(&mut run, 1);
        hold(&mut run, false);
        shots(&mut run, 100);
        assert_eq!(one.iter().map(|s| s.1).collect::<Vec<_>>(), [want]);
        slow.push(want);
    }
    slow.sort_unstable();
    assert_eq!(slow, [0, 1, 2, 3], "each in turn");
}

#[test]
fn those_left_share_the_cycle_evenly_and_a_returning_gun_is_taken_in() {
    let mut run = battery();
    hold(&mut run, true);
    shots(&mut run, 140);
    run.mounts[1].works = false;
    let fired = shots(&mut run, 600);
    assert!(gaps(&fired).iter().all(|&g| (40..=121).contains(&g)), "no double shot and no long hole: {:?}", gaps(&fired));
    assert!(gaps(&fired)[gaps(&fired).len() - 6..].iter().all(|&g| (40..=41).contains(&g)), "{:?}", gaps(&fired));
    run.mounts[2].works = false;
    run.mounts[3].works = false;
    let one = shots(&mut run, 600);
    assert!(gaps(&one).iter().skip(1).all(|&g| (120..=121).contains(&g)), "one gun keeps its cycle: {:?}", gaps(&one));
    run.mounts[1].works = true;
    run.mounts[2].works = true;
    let back = shots(&mut run, 600);
    assert!(gaps(&back).iter().all(|&g| (40..=121).contains(&g)), "{:?}", gaps(&back));
}

#[test]
fn linked_they_fire_together_and_neither_way_of_switching_gives_a_shot() {
    let mut run = battery();
    hold(&mut run, true);
    let mut fired = shots(&mut run, 75);
    run.owners[0].turn.linked = true;
    let volleys = shots(&mut run, 500);
    for volley in volleys.chunks(4) {
        assert!(volley.iter().all(|s| s.0 == volley[0].0) && volley.len() == 4, "{volleys:?}");
    }
    fired.extend(volleys);
    run.owners[0].turn.linked = false;
    fired.extend(shots(&mut run, 300));
    for gun in 0..4 {
        let own: Vec<_> = fired.iter().filter(|s| s.1 == gun).copied().collect();
        assert!(gaps(&own).iter().all(|&g| g >= 120), "gun {gun} never sooner than its cycle: {own:?}");
    }
}

#[test]
fn a_gun_that_cannot_fire_holds_nobody_up_and_other_guns_are_untouched() {
    let rows = rows_of(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(0.0, 400.0, -2000.0), 8.0, 0, 1, LIVE)], None);
    let mut run = Run::new(rows, gun(ROLE_DUAL));
    let mut second = run.mounts[0].clone();
    second.id = 2;
    second.axis = v(0.0, -1.0, 0.0); // it cannot bear on the target
    let mut third = run.mounts[0].clone();
    third.id = 3;
    for m in [&mut run.mounts[0], &mut second] {
        m.takes_turns = true;
    }
    run.mounts.push(second);
    run.mounts.push(third);
    run.owner_of.extend([0, 0]);
    let fired = shots(&mut run, 500);
    let of = |k: u32| fired.iter().filter(|s| s.1 == k).copied().collect::<Vec<_>>();
    assert!(of(1).is_empty());
    assert!(gaps(&of(0))[1..].iter().all(|&g| (120..=121).contains(&g)), "its own cycle: {:?}", gaps(&of(0)));
    assert!(gaps(&of(2)).iter().all(|&g| (120..=121).contains(&g)), "a gun that takes no turns: {:?}", gaps(&of(2)));
}
