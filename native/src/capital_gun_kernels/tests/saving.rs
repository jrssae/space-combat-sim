//! A captain's launchers keep their rounds for big ships: none at a fighter while a hostile capital is in the fight, or while a gun of
//! the same ship can take it.

use super::*;

const FIGHTER: i64 = 2;
const CAPITAL: i64 = 3;
const RACK: usize = 0;
const GUN: usize = 1;

// A ship with a missile launcher and an anti-fighter gun of 4 km, both on its back, a fighter `fighter_m` ahead and a warship
// `capital_m` ahead (0: none).
fn ship(fighter_m: f32, capital_m: f32, capital_flags: u32) -> Run {
    let mut bodies = vec![(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (FIGHTER, v(0.0, 300.0, -fighter_m), 8.0, 0, 1, LIVE)];
    if capital_m > 0.0 {
        bodies.push((CAPITAL, v(300.0, 300.0, -capital_m), 300.0, 1, 1, capital_flags));
    }
    let mut run = turrets(&bodies, launcher(ROLE_AF), 2, false);
    run.mounts[GUN].spec = gun(ROLE_AF);
    run
}

// What the launcher fired at in `seconds`.
fn launched_at(run: &mut Run, seconds: usize) -> Vec<i64> {
    (0..seconds * 60).flat_map(|_| run.tick().0).filter(|s| s.mount as usize == RACK).map(|s| s.target).collect()
}

#[test]
fn a_fighter_out_of_the_guns_reach_gets_a_missile_when_no_capital_is_about() {
    assert_eq!(launched_at(&mut ship(5000.0, 0.0, LIVE), 10), [FIGHTER]);
}

#[test]
fn no_missile_flies_at_a_fighter_while_a_hostile_capital_is_in_the_fight() {
    let mut run = ship(5000.0, 9000.0, LIVE);
    assert!(launched_at(&mut run, 30).is_empty(), "the warship is out of the launcher's reach, and worth the wait");
    run.rows.positions[2] = v(300.0, 300.0, -5500.0);
    assert_eq!(launched_at(&mut run, 10), [CAPITAL], "in reach, the round is for it, the fighter nearer or not");
}

#[test]
fn a_launcher_lets_go_of_its_fighter_when_a_capital_joins_the_fight() {
    let mut run = ship(5000.0, 40_000.0, LIVE);
    assert_eq!(launched_at(&mut run, 5), [FIGHTER], "a warship far away is in no fight");
    run.rows.positions[2] = v(300.0, 300.0, -9000.0);
    assert!(launched_at(&mut run, 30).is_empty());
    assert_eq!(run.mounts[RACK].target, 0);
}

#[test]
fn a_capital_out_of_the_fight_keeps_no_missile_back() {
    for flags in [LIVE | FLAG_DISABLED, LIVE | FLAG_HULK] {
        assert_eq!(launched_at(&mut ship(5000.0, 9000.0, flags), 10), [FIGHTER]);
    }
    let mut run = ship(5000.0, 9000.0, LIVE);
    run.rows.faction_ix[2] = 2;
    assert_eq!(launched_at(&mut run, 10), [FIGHTER], "a friend's ship is no target to wait for");
}

#[test]
fn a_fighter_a_gun_can_take_is_the_guns() {
    let mut run = ship(3000.0, 0.0, LIVE);
    assert!(launched_at(&mut run, 30).is_empty());
    assert_eq!(run.mounts[GUN].target, FIGHTER);
    run.mounts[GUN].works = false;
    assert_eq!(launched_at(&mut run, 10), [FIGHTER], "with the gun lost the launcher takes it");
}

#[test]
fn a_gun_that_cannot_turn_to_a_fighter_or_is_not_meant_for_one_leaves_it_to_the_launcher() {
    let mut run = ship(3000.0, 0.0, LIVE);
    run.rows.positions[1] = v(0.0, 1500.0, -2500.0);
    run.mounts[GUN].axis = v(0.0, -1.0, 0.0); // on the keel
    assert_eq!(launched_at(&mut run, 10), [FIGHTER]);
    for (role, capitals_only) in [(ROLE_AC, false), (ROLE_DUAL, true)] {
        let mut run = ship(3000.0, 0.0, LIVE);
        run.mounts[GUN].spec.role = role;
        run.mounts[GUN].capitals_only = capitals_only;
        assert_eq!(launched_at(&mut run, 10), [FIGHTER]);
    }
}

#[test]
fn a_launcher_takes_the_other_fighter_the_guns_cannot_reach() {
    let mut run = ship(3000.0, 0.0, LIVE);
    let far = rows_of(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (FIGHTER, v(0.0, 300.0, -3000.0), 8.0, 0, 1, LIVE), (7, v(0.0, 300.0, 5000.0), 8.0, 0, 1, LIVE)], None);
    run.rows = far;
    assert_eq!(launched_at(&mut run, 10), [7]);
}

#[test]
fn a_pilots_order_on_a_fighter_is_the_launchers_too() {
    let mut run = ship(3000.0, 9000.0, LIVE);
    (run.owners[0].order, run.owners[0].ordered) = (FIGHTER, true);
    assert_eq!(launched_at(&mut run, 10), [FIGHTER]);
}
