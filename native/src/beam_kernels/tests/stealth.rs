//! Beams at a stealthy ship: an emitter takes it only with a lock, one that is on runs out its time, a pilot aims by eye.

use super::*;
use crate::rows::Lock;
use crate::stealth::SHARED;

fn run(spec: BeamSpec, faction: u32) -> Run {
    let mut run = Run::new(rows_of(&[SHOOTER, (2, v(900.0, 0.0, -6500.0), 60.0, 1, faction, LIVE)], None), spec);
    run.rows.stealth.levels = vec![0, SHARED];
    run.rows.stealth.ranges_m = [[6000.0, 3000.0], [3000.0, 1200.0]];
    run
}

fn lend(run: &mut Run) {
    run.rows.stealth.locks = vec![Lock { target: 2, faction: 0, giver: 9 }];
}

#[test]
fn an_emitter_takes_a_stealthy_ship_only_with_a_lock() {
    let mut r = run(pulsed(), 1);
    r.owners[0].order = 2;
    assert!(r.steps(600).0.is_empty(), "in range and ordered, but no lock");
    assert_eq!(r.beams[0].target, 0);
    lend(&mut r);
    assert_eq!(r.steps(600).0.len(), 1, "a friend gives the lock");
}

#[test]
fn a_beam_that_is_on_when_the_lock_goes_runs_out_its_time() {
    let mut r = run(sustained(), 1);
    lend(&mut r);
    while r.beams[0].phase != FIRING {
        r.steps(1);
    }
    r.rows.stealth.locks.clear();
    let (hits, _) = r.steps(600);
    assert!((170..=181).contains(&hits.len()), "three seconds, once: {}", hits.len());
    assert_eq!(r.beams[0].target, 0);
}

#[test]
fn a_pilot_without_a_lock_aims_by_eye() {
    for (faction, lent, turns) in [(1, false, false), (1, true, true), (2, false, true)] {
        let mut r = run(pulsed(), faction);
        if lent {
            lend(&mut r);
        }
        r.beams[0].local_at = v(-100.0, 0.0, 0.0);
        r.beams[0].trigger = Some(OnTrigger { mode: 2, held: false, target: 2, ..OnTrigger::default() });
        r.steps(300);
        assert_eq!(r.beams[0].aim.x > 0.001, turns, "faction {faction}, lent {lent}: {:?}", r.beams[0].aim);
    }
}
