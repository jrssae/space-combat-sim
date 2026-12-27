//! Guns and launchers beside an enemy's civilians: a warship leaves those without guns alone, unless its people go after them or it has
//! orders to.

use super::*;

// Our warship and a hostile freighter in reach of its gun.
fn beside_a_freighter(spec: GunSpec) -> Run {
    let rows = rows_of(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(0.0, 400.0, -2000.0), 60.0, 0, 1, LIVE)], None);
    let mut run = Run::new(rows, spec);
    run.rows.prey.harmless = Arc::new([2].into());
    run
}

#[test]
fn a_warship_leaves_an_enemys_freighter_without_guns_alone() {
    for spec in [gun(ROLE_DUAL), gun(ROLE_AC), launcher(ROLE_DUAL)] {
        assert!(beside_a_freighter(spec).first_shots(300).is_none());
        let mut armed = beside_a_freighter(spec);
        armed.rows.prey.harmless = Arc::default();
        assert!(armed.first_shots(300).is_some(), "one with guns is an enemy like any other");
        let mut raider = beside_a_freighter(spec);
        raider.rows.prey.hunters = vec![true];
        assert!(raider.first_shots(300).is_some(), "raiders go after them");
        let mut other = beside_a_freighter(spec);
        other.rows.prey.hunters = vec![false, true];
        assert!(other.first_shots(300).is_none(), "their people's doing, not ours");
    }
}

#[test]
fn it_fires_at_one_it_was_ordered_onto_and_at_no_other() {
    let mut run = beside_a_freighter(gun(ROLE_DUAL));
    run.owners[0].order = 2;
    assert!(run.first_shots(300).is_some());
    run.owners[0].order = 0;
    run.tick();
    assert_eq!(run.mounts[0].target, 0, "the order is over: it lets go");
}

#[test]
fn a_smaller_ships_missiles_are_its_pilots_business() {
    let mut run = beside_a_freighter(gun(ROLE_DUAL));
    run.rows.kinds[0] = 0;
    assert!(run.first_shots(300).is_some());
}
