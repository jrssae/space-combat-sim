//! Beams beside an enemy's civilians without guns: spared, but for raiders, a people that hunts and orders.

use super::*;

fn beside_a_freighter() -> Run {
    let mut run = Run::new(rows_of(&[SHOOTER, (2, v(0.0, 0.0, -2000.0), 60.0, 0, 1, LIVE)], None), pulsed());
    run.rows.prey.harmless = Arc::new([2].into());
    run
}

#[test]
fn an_emitter_leaves_an_enemys_freighter_without_guns_alone() {
    assert!(beside_a_freighter().steps(600).0.is_empty());
    let mut armed = beside_a_freighter();
    armed.rows.prey.harmless = Arc::default();
    assert!(!armed.steps(600).0.is_empty(), "one with guns is an enemy like any other");
    let mut hunter = beside_a_freighter();
    hunter.rows.prey.hunters = vec![true];
    assert!(!hunter.steps(600).0.is_empty(), "a people that hunts burns it");
    let mut ordered = beside_a_freighter();
    ordered.owners[0].order = 2;
    assert!(!ordered.steps(600).0.is_empty(), "as does anybody told to");
}
