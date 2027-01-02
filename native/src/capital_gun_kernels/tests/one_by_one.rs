//! Launchers that take turns: one round at a time, for a ship's captain and on its pilot's trigger; the tubes that reload by themselves,
//! and the magazine that runs dry.

use super::*;
use crate::capital_gun_kernels::one_by_one::{Magazine, Tubes};

const RACKS: usize = 12;
const APART_S: f64 = 1.0;
const PRESS_S: f64 = 0.25;
const CYCLE_S: f64 = 12.0;

// `launchers` of `tubes` tubes each on a ship with a warship ahead, their rounds `apart_s` apart, `rounds` in the magazine.
fn ship(launchers: usize, tubes: usize, apart_s: f64, rounds: u32) -> Run {
    let bodies = [(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(0.0, 0.0, -2500.0), 300.0, 1, 1, LIVE)];
    let mut run = turrets(&bodies, GunSpec { cycle_s: CYCLE_S, ..launcher(ROLE_AF) }, launchers, false);
    for m in &mut run.mounts {
        (m.axis, m.apart_s) = (v(0.0, 0.0, -1.0), apart_s);
        m.tubes = Some(Tubes::new(tubes, 0));
    }
    run.owners[0].magazines = vec![Magazine { left: rounds, full: rounds }];
    run
}

fn racks(apart_s: f64) -> Run {
    ship(RACKS, 1, apart_s, 1000)
}

// The ticks of `seconds` at which rounds left, one entry a round, and which launcher each left.
fn launched(run: &mut Run, seconds: usize) -> Vec<(usize, u32)> {
    ticks(run, seconds * 60)
}

fn ticks(run: &mut Run, n: usize) -> Vec<(usize, u32)> {
    (0..n).flat_map(|tick| run.tick().0.into_iter().map(move |s| (tick, s.mount)).collect::<Vec<_>>()).collect()
}

fn pull(run: &mut Run, held: bool) {
    for m in &mut run.mounts {
        m.trigger.get_or_insert(OnTrigger::in_mode(3).unwrap()).pull(if held { 3 } else { 0 }, 2, [0.0; 3]);
    }
}

// A click: down for two ticks, then up for `up` more.
fn click(run: &mut Run, up: usize) -> usize {
    pull(run, true);
    let n = ticks(run, 2).len();
    pull(run, false);
    n + ticks(run, up).len()
}

#[test]
fn a_captains_racks_launch_one_after_the_other_and_as_many_as_their_cycle_gives() {
    let rounds = launched(&mut racks(APART_S), 24);
    assert!((23..=25).contains(&rounds.len()), "{} rounds in 24 s", rounds.len());
    assert!(rounds.windows(2).all(|w| w[1].0 - w[0].0 >= 59), "a second apart: {rounds:?}");
    let first: std::collections::HashSet<u32> = rounds.iter().take(RACKS).map(|r| r.1).collect();
    assert_eq!(first.len(), RACKS, "each rack in its turn");
}

#[test]
fn one_press_of_the_trigger_is_one_round() {
    let mut run = racks(APART_S);
    pull(&mut run, true);
    let mut held = 0;
    for _ in 0..10 * 60 {
        pull(&mut run, true); // the engine says so again every tick
        held += run.tick().0.len();
    }
    assert_eq!(held, 1, "held for 10 s");
    pull(&mut run, false);
    assert_eq!(launched(&mut run, 1).len(), 0);
    pull(&mut run, true);
    assert_eq!(run.tick().0.len(), 1, "the next press");
    pull(&mut run, false);
    pull(&mut run, true);
    let next = launched(&mut run, 3);
    assert_eq!(next.len(), 1, "a press too early waits for the next one");
    assert!(next[0].0 >= 55, "{next:?}");
}

#[test]
fn quick_presses_empty_every_loaded_tube_and_no_more() {
    for (launchers, tubes) in [(2, 2), (4, 1), (RACKS, 1)] {
        let all = launchers * tubes;
        let mut run = ship(launchers, tubes, PRESS_S, 1000);
        let mut left = Vec::new();
        for _ in 0..all + 4 {
            pull(&mut run, true);
            left.extend(ticks(&mut run, 3));
            pull(&mut run, false);
            left.extend(ticks(&mut run, 3)); // ten clicks a second, faster than the pause
        }
        left.extend(launched(&mut run, 4));
        assert_eq!(left.len(), all, "{launchers} launchers of {tubes}");
        assert!(launched(&mut run, 20).is_empty(), "the presses past the last loaded tube are forgotten");
    }
}

#[test]
fn a_short_pause_lies_between_two_rounds_and_the_launchers_alternate() {
    let mut run = ship(2, 2, PRESS_S, 1000);
    let mut rounds = Vec::new();
    for tick in 0..90 {
        pull(&mut run, tick % 4 < 2);
        rounds.extend(run.tick().0.into_iter().map(|s| (tick, s.mount)));
    }
    assert_eq!(rounds.iter().map(|r| r.1).collect::<Vec<_>>(), [0, 1, 0, 1]);
    assert!(rounds.windows(2).all(|w| (15..=17).contains(&(w[1].0 - w[0].0))), "{rounds:?}");
}

#[test]
fn each_tube_reloads_by_itself_from_when_it_fired() {
    let mut run = ship(2, 2, PRESS_S, 1000);
    // One round every 3 s: the fifth press, at 12 s, finds the first tube loaded again.
    for k in 0..8 {
        assert_eq!(click(&mut run, 178), 1, "press {k}");
    }
    // All four at once, then nothing until the first is back.
    let mut run = ship(2, 2, PRESS_S, 1000);
    let quick: usize = (0..4).map(|_| click(&mut run, 16)).sum();
    assert_eq!(quick, 4);
    pull(&mut run, true); // held, the press waits for a tube
    let next = launched(&mut run, 13);
    assert_eq!(next.len(), 1);
    assert!((next[0].0 + 4 * 18).abs_diff(12 * 60) <= 2, "{next:?}");
}

#[test]
fn a_magazine_runs_dry_and_the_tubes_stay_empty() {
    let mut run = ship(2, 2, APART_S, 7);
    let rounds = launched(&mut run, 60);
    assert_eq!(rounds.len(), 7);
    assert_eq!((run.owners[0].magazines[0].left, run.owners[0].ran_dry), (0, true));
    assert!(run.mounts.iter().all(|m| m.target == 0), "a launcher without rounds looks for no target");
    pull(&mut run, true);
    assert!(launched(&mut run, 20).is_empty(), "nor does the trigger find one");
    run.owners[0].refill();
    assert!(launched(&mut run, 5).is_empty(), "the presses meanwhile are forgotten");
}

#[test]
fn a_lost_launcher_takes_its_tubes_with_it() {
    let mut run = ship(2, 2, PRESS_S, 1000);
    run.mounts[0].works = false;
    let n: usize = (0..6).map(|_| click(&mut run, 16)).sum();
    assert_eq!(n, 2);
}

#[test]
fn each_round_leaves_the_tube_whose_turn_it_is() {
    let mut run = ship(1, 6, PRESS_S, 1000);
    let places: Vec<Vector3> = (0..6).map(|k| v(10.0 * k as f32, 3.0, 0.0)).collect();
    run.mounts[0].tubes.as_mut().unwrap().mouths = places.clone();
    let mut starts = Vec::new();
    for _ in 0..6 {
        pull(&mut run, true);
        starts.extend(run.tick().0.into_iter().map(|s| s.start));
        pull(&mut run, false);
        (0..20).for_each(|_| drop(run.tick()));
    }
    let base = sub(starts[0], places[0]);
    assert_eq!(starts, places.iter().map(|&p| add(base, p)).collect::<Vec<_>>(), "one from each, in their order");
    let tubes = run.mounts[0].tubes.as_ref().unwrap();
    assert_eq!(tubes.loaded(run.now_s, 6), 0, "all six are empty");
    assert_eq!(tubes.loaded(run.now_s + CYCLE_S, 2), 0b11, "the first two to fire are the last two rounds");
}
