//! Launchers that take turns: one round at a time, for a ship's captain and on its pilot's trigger.

use super::*;

const RACKS: usize = 12;
const APART_S: f64 = 1.0;
const CYCLE_S: f64 = 12.0;

// Twelve racks on a ship with a warship ahead.
fn racks(apart_s: f64) -> Run {
    let bodies = [(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(0.0, 0.0, -2500.0), 300.0, 1, 1, LIVE)];
    let mut run = turrets(&bodies, GunSpec { cycle_s: CYCLE_S, ..launcher(ROLE_AF) }, RACKS, false);
    for m in &mut run.mounts {
        (m.axis, m.apart_s) = (v(0.0, 0.0, -1.0), apart_s);
    }
    run
}

// The ticks of `seconds` at which rounds left, one entry a round, and which rack each left.
fn launched(run: &mut Run, seconds: usize) -> Vec<(usize, u32)> {
    (0..seconds * 60).flat_map(|tick| run.tick().0.into_iter().map(move |s| (tick, s.mount)).collect::<Vec<_>>()).collect()
}

fn pull(run: &mut Run, held: bool) {
    for m in &mut run.mounts {
        m.trigger.get_or_insert(OnTrigger::in_mode(3).unwrap()).pull(if held { 3 } else { 0 }, 2, [0.0; 3]);
    }
}

#[test]
fn a_captains_racks_launch_one_after_the_other_and_as_many_as_their_cycle_gives() {
    let salvo = launched(&mut racks(0.0), 1);
    assert_eq!(salvo.len(), RACKS, "without turns they all go at once");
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
    assert_eq!(next.len(), 1, "a press too early waits, held, for the next one");
    assert!(next[0].0 >= 55, "{next:?}");
}
