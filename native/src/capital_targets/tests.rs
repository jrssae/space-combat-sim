// What a capital's mounts take for a target, by the one rule its beams and its guns share (test builds only).
use godot::builtin::Basis;

use super::*;
use crate::relations::{FRIENDLY, HOSTILE};
use crate::rows::{FLAG_DISGUISE_SHIFT, FLAG_HULK};

const OURS: u32 = 0;
const THEIRS: u32 = 1;
const OWN: [i64; 2] = [1, 5];
const ENEMY: usize = 1;

// Row 0 our ship (body 1), row 1 an enemy fighter (body 2) with a target marker of its own.
fn rows() -> Rows {
    let mut rows = Rows::default();
    for (body, side, kind) in [(1, OURS, KIND_CAPITAL), (2, THEIRS, KIND_SHIP)] {
        rows.body_ids.push(body);
        rows.ids.push(body + 1000);
        rows.faction_ix.push(side);
        rows.positions.push(Vector3::ZERO);
        rows.bases.push(Basis::IDENTITY);
        rows.kinds.push(kind);
        rows.flags.push(FLAG_HULL_ACTIVE);
        rows.is_mine.push(false);
        rows.is_static.push(false);
        rows.radii.push(10.0);
    }
    rows
}

fn at_war() -> Relations {
    Relations::new(2, &[FRIENDLY, HOSTILE, HOSTILE, FRIENDLY]).expect("two sides")
}

fn taken(rows: &Rows, tier: bool) -> bool {
    enemy(rows, &at_war(), 0, &OWN, (0, None), ENEMY, tier)
}

#[test]
fn an_enemy_in_play_is_a_target_and_so_is_a_far_one_for_who_reaches_it() {
    let mut r = rows();
    assert!(taken(&r, false) && taken(&r, true));
    r.flags[ENEMY] = FLAG_TIER;
    assert!(!taken(&r, false) && taken(&r, true), "a far row only with `tier`");
    r.flags[ENEMY] = FLAG_HULL_ACTIVE | FLAG_HULK;
    assert!(taken(&r, false), "whether to spend a shot on a hulk is the weapon's own");
    assert!(!enemy(&r, &at_war(), 0, &OWN, (0, None), 2, true), "no such row");
}

#[test]
fn what_is_no_ship_of_an_enemy_in_play_is_none() {
    let refused = |change: fn(&mut Rows)| {
        let mut r = rows();
        change(&mut r);
        !taken(&r, true)
    };
    assert!(refused(|r| r.flags[ENEMY] |= FLAG_SHELTERED), "sheltered in a station");
    assert!(refused(|r| r.flags[ENEMY] = 0), "out of play");
    assert!(refused(|r| r.is_mine[ENEMY] = true), "a mine");
    assert!(refused(|r| r.is_static[ENEMY] = true), "a rock");
    assert!(refused(|r| r.kinds[ENEMY] = 2), "neither a ship nor a capital, and not where it is sent");
    assert!(refused(|r| r.body_ids[ENEMY] = OWN[1]), "one of its own bodies");
    assert!(refused(|r| r.ids[ENEMY] = r.body_ids[ENEMY]), "a piece of a hull with no marker");
    assert!(refused(|r| r.faction_ix[ENEMY] = OURS), "its own side");
}

#[test]
fn a_disguised_enemy_is_taken_for_what_it_shows() {
    let mut r = rows();
    r.flags[ENEMY] |= (OURS + 1) << FLAG_DISGUISE_SHIFT;
    assert!(!hostile(&r, &at_war(), 0, ENEMY) && !taken(&r, true));
}
