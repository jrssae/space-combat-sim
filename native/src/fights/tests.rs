use godot::builtin::Vector3;

use super::*;

const EA: u32 = 0;
const FRIEND: u32 = 1;
const FOE: u32 = 2;
const REACH_M: f64 = 20_000.0;

fn table() -> Relations {
    let mut t = vec![HOSTILE; 9];
    for (a, b) in [(EA, EA), (EA, FRIEND), (FRIEND, EA), (FRIEND, FRIEND), (FOE, FOE)] {
        t[(a * 3 + b) as usize] = FRIENDLY;
    }
    Relations::new(3, &t).expect("three factions")
}

fn rows(ships: &[(u32, f32)]) -> Rows {
    let mut rows = Rows::default();
    for (k, &(side, x)) in ships.iter().enumerate() {
        rows.body_ids.push(100 + k as i64);
        rows.ids.push(1000 + k as i64);
        rows.faction_ix.push(side);
        rows.positions.push(Vector3::new(x, 0.0, 0.0));
        rows.kinds.push(0);
        rows.flags.push(FLAG_HULL_ACTIVE);
        rows.is_static.push(false);
        rows.hull_fraction.push(1.0);
        rows.roles.push(0);
    }
    rows
}

fn found(rows: &Rows, side: u32) -> Option<(usize, usize)> {
    ally_and_foe(rows, &table(), side, REACH_M)
}

#[test]
fn an_ally_fights_while_an_enemy_is_near_it() {
    let mut r = rows(&[(EA, 0.0), (FRIEND, 50_000.0), (FOE, 65_000.0), (FOE, 40_000.0)]);
    assert_eq!(found(&r, EA), Some((1, 3)), "a friend's ship, and its nearest enemy");
    assert_eq!(found(&r, FOE), Some((2, 1)));
    r.flags[2] |= FLAG_DISABLED;
    r.flags[3] |= FLAG_HULK;
    assert_eq!(found(&r, EA), None, "wrecks fight nobody");
}

#[test]
fn too_far_apart_or_with_nobody_armed_there_is_no_fight() {
    assert_eq!(found(&rows(&[(EA, 0.0), (FOE, 20_100.0)]), EA), None);
    let mut r = rows(&[(EA, 0.0), (FOE, 5_000.0)]);
    r.roles[0] = crate::rows::ROLE_CIVILIAN;
    assert_eq!(found(&r, EA), None, "a freighter alone");
    r.roles[0] = 0;
    assert_eq!(found(&r, EA), Some((0, 1)));
    r.hull_fraction[1] = 0.0;
    assert_eq!(found(&r, EA), None);
}

#[test]
fn an_enemy_that_can_fight_is_near_a_place_or_not() {
    let near = |r: &Rows, side: u32, x: f32| foe_near(r, &table(), side, Vector3::new(x, 0.0, 0.0), REACH_M);
    let mut r = rows(&[(EA, 0.0), (FOE, 30_000.0)]);
    assert!(near(&r, EA, 12_000.0) && !near(&r, EA, 9_000.0));
    assert!(near(&r, FOE, 0.0) && !near(&r, FOE, 30_000.0), "its own side is no enemy");
    r.roles[1] = crate::rows::ROLE_CIVILIAN;
    assert!(!near(&r, EA, 30_000.0), "a freighter fights nobody");
}
