// Repair from outside: a hurt section, its parts and the hull come back, what is lost does not.
use godot::builtin::Vector3;

use crate::damage_store::capital::{self as cap, Capital, Part, Rules, Section};
use crate::damage_store::{DamageStore, Hull, Log, LOG_WIDTH};

const HULL: f64 = 10_000.0;
const BOW: i64 = 0;
const STERN: i64 = 1;
const BRIDGE: i64 = 2;
const REACTOR: i64 = 3;

fn ship() -> Capital {
    let rules = Rules { subsystem_hull_share: 0.5, power_stage_at: 0.5, power_stage_level: 0.5, reactor_shutdown_at: 0.1, hulk_below: 0.1 };
    let section = |kind: u8, hp: f64, z: f32| Section {
        kind,
        max_hp: hp,
        hp,
        state: cap::INTACT,
        lo: Vector3::new(-20.0, -20.0, z),
        end: Vector3::new(20.0, 20.0, z + 100.0),
        mounts: vec![],
        engines: vec![],
        bays: vec![],
    };
    let turret = |section: i64| Part { section: section as i32, pos: Vector3::ZERO, reach: 10.0, max_hp: 800.0, hp: 800.0, alive: true };
    let sections = vec![section(0, 4000.0, 0.0), section(0, 4000.0, 100.0), section(cap::KIND_BRIDGE, 1000.0, 200.0), section(cap::KIND_REACTOR, 1000.0, 300.0)];
    Capital::new(rules, sections, vec![turret(BOW), turret(STERN)], vec![], vec![], HULL)
}

fn hurt(c: &mut Capital, section: i64, damage: f64) {
    c.hit_part(cap::PART_SECTION, section, damage, &mut Log::default());
}

fn mend(c: &mut Capital, section: i64, share: f64) -> f64 {
    c.mend(section, share, &mut Log::default())
}

fn near(a: f64, b: f64) {
    assert!((a - b).abs() < 1e-6, "{a} is not {b}");
}

#[test]
fn a_hurt_section_and_the_hull_come_back_together() {
    let mut c = ship();
    hurt(&mut c, BOW, 1000.0);
    hurt(&mut c, STERN, 600.0);
    near(mend(&mut c, BOW, 0.1), 400.0);
    near(c.sections[0].hp, 3400.0);
    near(c.hull_hp, HULL - 1200.0);
    assert_eq!(c.sections[0].state, cap::DAMAGED);
    near(mend(&mut c, BOW, 1.0), 600.0);
    assert_eq!((c.sections[0].hp, c.sections[0].state), (4000.0, cap::INTACT));
    near(c.hull_hp, HULL - 600.0);
    assert!(!c.mendable(BOW), "the stern's wound is mended at the stern");
    assert_eq!(mend(&mut c, BOW, 1.0), 0.0);
    assert!(c.mendable(STERN));
    mend(&mut c, STERN, 1.0);
    near(c.hull_hp, HULL);
}

#[test]
fn a_bridge_gives_the_hull_what_it_had_cost_it() {
    let mut c = ship();
    hurt(&mut c, BRIDGE, 400.0);
    near(c.hull_hp, HULL - 200.0);
    near(mend(&mut c, BRIDGE, 0.2), 100.0);
    near(mend(&mut c, BRIDGE, 1.0), 100.0);
    near(c.hull_hp, HULL);
}

#[test]
fn a_reactor_gives_full_power_again_and_says_so() {
    let mut c = ship();
    hurt(&mut c, REACTOR, 600.0);
    assert_eq!(c.power(), 0.5);
    let mut log = Log::default();
    c.mend(REACTOR, 0.2, &mut log);
    assert_eq!(c.power(), 1.0);
    assert!(log.entries.chunks(LOG_WIDTH).any(|e| e[0] as u8 == cap::DRIVE_CHANGED));
}

#[test]
fn a_living_turret_is_mended_and_a_lost_one_stays_lost() {
    let mut c = ship();
    c.hit_part(cap::PART_MOUNT, 0, 400.0, &mut Log::default());
    c.hit_part(cap::PART_MOUNT, 1, 800.0, &mut Log::default());
    assert!(c.mendable(BOW));
    mend(&mut c, BOW, 0.25);
    near(c.mounts[0].hp, 600.0);
    mend(&mut c, BOW, 0.25);
    near(c.mounts[0].hp, 800.0);
    near(c.hull_hp, HULL);
    mend(&mut c, STERN, 1.0);
    assert!(!c.mounts[1].alive && c.mounts[1].hp == 0.0);
}

#[test]
fn a_lost_section_stays_lost_and_its_points_with_it() {
    let mut c = ship();
    hurt(&mut c, BOW, 4000.0);
    hurt(&mut c, BOW, 500.0); // through the wreck of the bow, off the hull
    near(c.hull_hp, HULL - 4500.0);
    assert!(!c.mendable(BOW));
    assert_eq!(mend(&mut c, BOW, 1.0), 0.0);
    near(mend(&mut c, STERN, 1.0), 500.0);
    near(c.hull_hp, HULL - 4000.0);
    assert!(c.sections[0].lost() && !c.mendable(STERN));
}

#[test]
fn a_hulk_a_wreck_and_a_wrong_section_get_nothing() {
    let mut c = ship();
    hurt(&mut c, BOW, 1000.0);
    assert_eq!(mend(&mut c, 9, 1.0) + mend(&mut c, -1, 1.0) + mend(&mut c, BOW, 0.0) + mend(&mut c, BOW, f64::NAN), 0.0);
    c.scuttle(&mut Log::default());
    assert_eq!(mend(&mut c, BOW, 1.0), 0.0);
    assert!(!c.mendable(BOW));
}

#[test]
fn a_repair_raises_the_lowest_a_healing_hull_has_been() {
    let mut c = ship();
    c.set_healing(-1, 0.001, 10.0, 0.1, 0.0);
    hurt(&mut c, BOW, 3000.0);
    near(c.healable(), 1000.0);
    mend(&mut c, BOW, 0.25);
    near(c.hull_low, HULL - 2000.0);
    near(c.healable(), 1000.0);
}

#[test]
fn a_one_piece_hull_is_mended_to_full_and_a_dead_one_is_not() {
    let mut h = Hull::new(100.0);
    h.set_healing(0.01, 1.0, 0.2, 0.0);
    h.apply(80.0);
    assert_eq!(h.mend(30.0), 30.0);
    assert_eq!((h.hp, h.healable()), (50.0, 20.0));
    assert_eq!(h.mend(90.0), 50.0);
    assert_eq!(h.mend(-5.0) + h.mend(f64::NAN), 0.0);
    h.apply(100.0);
    assert_eq!((h.mend(50.0), h.hp), (0.0, 0.0));
}

#[test]
fn the_store_keeps_a_capitals_two_totals_one_number() {
    let mut store = DamageStore::default();
    let hull = store.hulls.add(Hull::new(HULL)) as i64;
    let ledger = store.capitals.add(ship()) as i64;
    let mut log = Log::default();
    let taken = store.capitals.get_mut(ledger).unwrap().hit_part(cap::PART_SECTION, BOW, 1000.0, &mut log);
    store.hulls.get_mut(hull).unwrap().apply(taken);
    assert_eq!(store.mend_capital(ledger, hull, BOW, 0.1, &mut log), 400.0);
    assert_eq!(store.hulls.get(hull).unwrap().hp, store.capitals.get(ledger).unwrap().hull_hp);
    store.hulls.get_mut(hull).unwrap().apply(HULL);
    assert_eq!(store.mend_capital(ledger, hull, BOW, 0.1, &mut log), 0.0);
}
