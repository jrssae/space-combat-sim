//! Guns, launchers and rounds at a stealthy ship: nothing aims at it without a lock, a pilot shoots by eye, a round flies straight.

use super::*;
use crate::rows::Lock;
use crate::stealth::SHARED;

const FAR: Vector3 = Vector3::new(600.0, 0.0, -7000.0);

// Row `j` is a big stealthy ship: locked from 6 km by a warship, homed on within 1 km.
fn cloak(run: &mut Run, j: usize) {
    let marks = &mut run.rows.stealth;
    marks.levels = vec![0; run.rows.body_ids.len()];
    marks.levels[j] = SHARED;
    marks.ranges_m = [[6000.0, 3000.0], [3000.0, 1200.0]];
    marks.home_m = 1000.0;
}

// Side 0 holds the lock on body 2, from a friend.
fn lend(run: &mut Run) {
    run.rows.stealth.locks = vec![Lock { target: 2, faction: 0, giver: 9 }];
}

fn long_gun() -> GunSpec {
    GunSpec { range_m: 9000.0, lifetime_s: 5.5, ..gun(ROLE_AC) }
}

fn facing(at: Vector3, faction: u32, spec: GunSpec) -> Run {
    Run::new(rows_of(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, at, 60.0, 1, faction, LIVE)], None), spec)
}

#[test]
fn a_gun_or_launcher_takes_a_stealthy_ship_only_with_a_lock() {
    for spec in [long_gun(), GunSpec { range_m: 9000.0, lifetime_s: 40.0, ..launcher(ROLE_DUAL) }] {
        let mut run = facing(FAR, 1, spec);
        assert!(run.first_shots(200).is_some(), "no stealth");
        let mut run = facing(FAR, 1, spec);
        cloak(&mut run, 1);
        run.owners[0].order = 2;
        assert!(run.first_shots(200).is_none(), "in range and ordered, but no lock");
        lend(&mut run);
        assert!(run.first_shots(200).is_some(), "a friend gives the lock");
        run.rows.stealth.locks.clear();
        run.tick();
        assert_eq!(run.mounts[0].target, 0, "the lock is lost: it lets go");
        run.rows.positions[1] = v(600.0, 0.0, -5500.0);
        assert!(run.first_shots(900).is_some(), "its own lock");
    }
}

#[test]
fn a_pilot_without_a_lock_shoots_by_eye() {
    let mut run = crossing_pair(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(0.0, 0.0, -6500.0), 60.0, 1, 1, LIVE)], long_gun());
    cloak(&mut run, 1);
    let fire = |run: &mut Run| {
        for m in &mut run.mounts {
            m.trigger = Some(OnTrigger { mode: 1, held: true, target: 2, ..OnTrigger::default() });
        }
        run.first_shots(200).expect("the guns still fire").0
    };
    assert!(fire(&mut run).iter().all(|s| s.velocity.x == 0.0), "parallel, as with nothing selected");
    lend(&mut run);
    assert!(fire(&mut run).iter().all(|s| s.velocity.x != 0.0), "with a lock they cross at its range");
    run.rows.stealth.locks.clear();
    run.rows.faction_ix[1] = 2;
    assert!(fire(&mut run).iter().all(|s| s.velocity.x != 0.0), "a friend's ship hides from no friend");
}

// A round of the ship at the origin at body 2, flying along -z at 350 m/s from `at`; the target crosses its line.
fn steered(run: &Run, missiles: &mut Vec<Missile>, at: Vector3) -> Option<Vector3> {
    let rows = &run.rows;
    let world = GunWorld {
        rows,
        hull_rows: &[],
        owner_rows: &[],
        hostile: &run.hostile,
        factions: 3,
        row_of: |id: i64| rows.body_ids.iter().position(|&b| b == id),
        rest: Vector3::ZERO,
        tier_targets: false,
    };
    let mut bolts = Bolts::default();
    bolts.insert_owned(-1, at, v(0.0, 0.0, -350.0), 0, 1, 3, 2.0, 40.0, [1.0; 4], 0, 99.0, 0);
    let mut out = Vec::new();
    steer_missiles(missiles, &bolts, &run.owners, &world, DT, &mut out);
    out.first().map(|&(_, turned)| turned)
}

#[test]
fn a_round_flies_straight_without_a_lock_and_homes_with_one_or_from_near() {
    let round = |leaving| Missile { bolt: -1, target: 2, mount: 0, nav_gain: 4.0, turn_rad_s: 0.6, warhead: 1, leaving, speeding: None };
    let mut run = facing(v(600.0, 0.0, -7000.0), 1, launcher(ROLE_DUAL));
    cloak(&mut run, 1);
    run.rows.velocities[1] = v(100.0, 0.0, 0.0);
    let mut flying = vec![round(None)];
    assert_eq!(steered(&run, &mut flying, v(0.0, 0.0, -300.0)), None, "straight on");
    assert_eq!(flying[0].target, 2, "its target is kept");
    lend(&mut run);
    assert!(steered(&run, &mut flying, v(0.0, 0.0, -300.0)).is_some_and(|w| w.x > 0.0), "the lock is back");
    run.rows.stealth.locks.clear();
    assert_eq!(steered(&run, &mut flying, v(0.0, 0.0, -6000.0 + 200.0)), None, "past the hull's reach");
    assert!(steered(&run, &mut flying, v(0.0, 0.0, -6500.0)).is_some_and(|w| w.x > 0.0), "within a kilometer of the hull");
    // One just fired by a pilot turns onto the bow's way and keeps its target.
    let mut fresh = vec![round(Some(Leaving { bow: Some(v(0.0, 0.0, -1.0)), base: Vector3::ZERO }))];
    steered(&run, &mut fresh, v(0.0, 0.0, -300.0));
    assert_eq!((fresh[0].target, fresh[0].leaving), (2, None), "on its way, for when a lock comes");
    // The ship that fired it is gone: only its side's lock counts.
    run.rows.body_ids[0] = 77;
    assert_eq!(steered(&run, &mut flying, v(0.0, 0.0, -300.0)), None);
    lend(&mut run);
    assert!(steered(&run, &mut flying, v(0.0, 0.0, -300.0)).is_some());
}

#[test]
fn a_launcher_on_the_trigger_without_a_lock_fires_along_the_bow_at_the_ship_it_has_selected() {
    let mut run = facing(v(5000.0, 0.0, -5000.0), 1, launcher(ROLE_DUAL));
    cloak(&mut run, 1);
    let fire = |run: &mut Run| {
        run.mounts[0].trigger = Some(OnTrigger { mode: 1, held: true, target: 2, ..OnTrigger::default() });
        run.mounts[0].ready_at = 0.0;
        run.first_shots(3).expect("fires").0[0]
    };
    let blind = fire(&mut run);
    assert!(blind.velocity.x.abs() < 1e-3 && blind.velocity.z < 0.0, "ahead: {:?}", blind.velocity);
    assert_eq!(blind.target, 2, "it homes once a lock or the last kilometer lets it");
    lend(&mut run);
    assert!(fire(&mut run).velocity.x > 1.0, "with a lock toward it");
}
