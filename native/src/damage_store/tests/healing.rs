// Healing hulls (D12.11, Q297): the quiet time, the even split, the limit, what never comes back, and when it stands still.
use godot::builtin::Vector3;

use crate::damage_store::capital::{self as cap, Capital, Part, Rules, Section};
use crate::damage_store::{DamageStore, Hull, Log, LOG_WIDTH};

const RULES: Rules = Rules {
    subsystem_hull_share: 0.5,
    power_stage_at: 0.5,
    power_stage_level: 0.5,
    reactor_shutdown_at: 0.1,
    hulk_below: 0.1,
};
const HULL: f64 = 10_000.0;
/// 0.1 % of `HULL` a second, a section quiet for 10 s, 20 % of it in all.
const RATE: f64 = 0.001;
const QUIET_S: f64 = 10.0;
const LIMIT: f64 = 0.2;
const STEP: f64 = 0.5;

const BOW: i64 = 0;
const STERN: i64 = 1;
const BRIDGE: i64 = 2;
const REACTOR: i64 = 3;

fn ship() -> Capital {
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
    let turret = Part {
        section: BOW as i32,
        pos: Vector3::new(0.0, 20.0, 50.0),
        reach: 10.0,
        max_hp: 800.0,
        hp: 800.0,
        alive: true,
    };
    let sections = vec![section(0, 4000.0, 0.0), section(0, 4000.0, 100.0), section(cap::KIND_BRIDGE, 1000.0, 200.0), section(cap::KIND_REACTOR, 1000.0, 300.0)];
    let mut c = Capital::new(RULES, sections, vec![turret], vec![], vec![], HULL);
    c.set_healing(-1, RATE, QUIET_S, LIMIT, 0.0);
    c
}

fn hurt(c: &mut Capital, section: i64, damage: f64) {
    c.hit_part(cap::PART_SECTION, section, damage, &mut Log::default());
}

// `seconds` of steps; the hull points regained.
fn run(c: &mut Capital, seconds: f64) -> f64 {
    let steps = (seconds / STEP).round() as usize;
    (0..steps).map(|_| c.heal_step(STEP, &mut Log::default())).sum()
}

fn near(a: f64, b: f64) {
    assert!((a - b).abs() < 1e-6, "{a} is not {b}");
}

#[test]
fn a_section_heals_once_it_was_quiet_for_ten_seconds() {
    let mut c = ship();
    hurt(&mut c, BOW, 1000.0);
    assert_eq!(run(&mut c, 10.0), 0.0, "ten seconds of quiet first");
    near(run(&mut c, 10.0), RATE * HULL * 10.0);
    near(c.sections[0].hp, 3100.0);
    near(c.hull_hp, HULL - 900.0);
    hurt(&mut c, BOW, 100.0);
    assert_eq!(run(&mut c, 10.0), 0.0, "a new hit starts the quiet time again");
    assert!(run(&mut c, STEP) > 0.0);
}

#[test]
fn a_hit_just_before_a_step_never_heals_early() {
    let mut c = ship();
    run(&mut c, 30.0);
    hurt(&mut c, BOW, 1000.0);
    // The 20th step ends ten seconds after the hit: nothing yet.
    for _ in 0..20 {
        assert_eq!(c.heal_step(STEP, &mut Log::default()), 0.0);
    }
    assert!(c.heal_step(STEP, &mut Log::default()) > 0.0);
}

#[test]
fn a_hit_on_a_part_starts_its_sections_quiet_time_again() {
    let mut c = ship();
    hurt(&mut c, BOW, 1000.0);
    run(&mut c, 9.0);
    c.hit_part(cap::PART_MOUNT, 0, 100.0, &mut Log::default());
    assert_eq!(run(&mut c, 9.0), 0.0);
    assert!(run(&mut c, 2.0) > 0.0);
    assert_eq!(c.mounts[0].hp, 700.0, "a part itself never heals");
}

#[test]
fn the_wounds_share_the_rate_and_what_one_cannot_use_goes_to_the_others() {
    let mut c = ship();
    hurt(&mut c, BOW, 1000.0);
    hurt(&mut c, STERN, 3.0);
    run(&mut c, 10.0);
    c.heal_step(STEP, &mut Log::default());
    near(c.sections[0].hp, 3002.5);
    near(c.sections[1].hp, 3999.5);
    let mut log = Log::default();
    c.heal_step(STEP, &mut log);
    near(c.sections[0].hp, 3007.0);
    assert_eq!(c.sections[1].hp, 4000.0);
    assert_eq!((c.sections[0].state, c.sections[1].state), (cap::DAMAGED, cap::INTACT));
    let codes: Vec<u8> = log.entries.chunks(LOG_WIDTH).map(|e| e[0] as u8).collect();
    assert_eq!(codes, vec![cap::SEC_HP, cap::SEC_HP, cap::HULL_HP, cap::HEALED, cap::SECTION_CHANGED]);
}

#[test]
fn only_a_quiet_section_heals_while_another_is_under_fire() {
    let mut c = ship();
    hurt(&mut c, BOW, 1000.0);
    hurt(&mut c, STERN, 1000.0);
    run(&mut c, 8.0);
    hurt(&mut c, STERN, 10.0);
    run(&mut c, 4.0);
    near(c.sections[0].hp, 3020.0);
    assert_eq!(c.sections[1].hp, 2990.0);
}

#[test]
fn it_heals_a_fifth_of_its_hull_and_no_more_until_it_is_repaired() {
    let mut c = ship();
    hurt(&mut c, BOW, 3500.0);
    run(&mut c, 1000.0);
    near(c.sections[0].hp, 2500.0);
    near(c.hull_hp, HULL - 1500.0);
    hurt(&mut c, STERN, 500.0);
    assert_eq!(run(&mut c, 1000.0), 0.0, "quiet for long: the limit stands");
    c.set_healing(-1, 0.0, QUIET_S, LIMIT, 0.0);
    c.set_healing(-1, RATE, QUIET_S, LIMIT, 0.0);
    assert_eq!(run(&mut c, 1000.0), 0.0, "out of play and back is no fresh start");
    c.restore();
    assert_eq!(c.heal.as_ref().map(|h| h.healed), Some(0.0));
    hurt(&mut c, BOW, 500.0);
    assert_eq!(run(&mut c, 10.0), 0.0, "its quiet time started again too");
    assert!(run(&mut c, 1.0) > 0.0);
}

#[test]
fn half_the_rate_heals_half_as_much() {
    let mut c = ship();
    c.set_healing(-1, 0.5 * RATE, QUIET_S, LIMIT, 0.0);
    hurt(&mut c, BOW, 1000.0);
    run(&mut c, 10.0);
    near(run(&mut c, 20.0), 100.0);
}

#[test]
fn the_bridge_and_the_reactor_give_the_hull_back_what_they_cost_it() {
    let mut c = ship();
    hurt(&mut c, BRIDGE, 200.0);
    hurt(&mut c, REACTOR, 600.0);
    near(c.hull_hp, HULL - 400.0);
    assert_eq!(c.power(), 0.5);
    let mut drive_changes = 0;
    for _ in 0..200 {
        let mut log = Log::default();
        c.heal_step(STEP, &mut log);
        drive_changes += log.entries.chunks(LOG_WIDTH).filter(|e| e[0] as u8 == cap::DRIVE_CHANGED).count();
    }
    assert_eq!((c.sections[2].hp, c.sections[3].hp), (1000.0, 1000.0));
    near(c.hull_hp, HULL);
    assert!(c.hull_hp <= HULL);
    assert_eq!((c.power(), drive_changes), (1.0, 1), "its full power came back, told once");
}

#[test]
fn what_is_lost_stays_lost() {
    let mut c = ship();
    hurt(&mut c, BOW, 5000.0);
    assert!(c.sections[0].lost() && !c.mounts[0].alive);
    let hull = c.hull_hp;
    assert_eq!(run(&mut c, 100.0), 0.0, "nothing else is hurt, so nothing heals");
    assert_eq!((c.sections[0].hp, c.hull_hp), (0.0, hull));
    assert!(c.sections[0].lost() && !c.mounts[0].alive);
}

#[test]
fn nothing_heals_while_disabled_destroyed_or_paused_or_without_the_rule() {
    let hurt_ship = || {
        let mut c = ship();
        hurt(&mut c, BOW, 1000.0);
        c
    };
    let mut hulk = hurt_ship();
    hulk.scuttle(&mut Log::default());
    assert_eq!(run(&mut hulk, 60.0), 0.0);
    let mut wreck = hurt_ship();
    hurt(&mut wreck, REACTOR, 1000.0);
    assert!(wreck.destroyed);
    assert_eq!(run(&mut wreck, 60.0), 0.0);
    let mut shielded = hurt_ship();
    shielded.pause_healing(true);
    assert_eq!(run(&mut shielded, 60.0), 0.0);
    shielded.pause_healing(false);
    assert!(run(&mut shielded, STEP) > 0.0, "it was quiet all the while");
    let mut other = hurt_ship();
    other.heal = None;
    other.set_healing(-1, 0.0, QUIET_S, LIMIT, 0.0);
    assert_eq!(other.heal, None);
    assert_eq!(run(&mut other, 60.0), 0.0);
}

#[test]
fn the_store_raises_both_totals_alike_and_leaves_a_wreck_alone() {
    let mut store = DamageStore::default();
    let hull = store.hulls.add(Hull::new(HULL)) as i64;
    let mut c = ship();
    c.set_healing(hull, RATE, QUIET_S, LIMIT, 0.0);
    let plain = store.capitals.add(Capital::new(RULES, vec![], vec![], vec![], vec![], HULL));
    let id = store.capitals.add(c);
    for (section, damage) in [(BOW, 700.0), (BRIDGE, 333.0)] {
        let removed = store.capitals.get_mut(id as i64).unwrap().hit_part(cap::PART_SECTION, section, damage, &mut Log::default());
        store.hulls.get_mut(hull).unwrap().apply(removed);
    }
    assert_ne!(plain, id);
    let mut steps = 0;
    for _ in 0..400 {
        let out = store.heal_step(STEP);
        steps += usize::from(out.healed == vec![id as i64]);
        assert_eq!(store.hulls.get(hull).unwrap().hp, store.capitals.get(id as i64).unwrap().hull_hp);
    }
    assert_eq!(steps, 207, "1 033 points at 5 a step, then nothing");
    assert_eq!(store.heal_step(STEP), crate::damage_store::healing::HealOut::default());
    store.capitals.get_mut(id as i64).unwrap().hit_part(cap::PART_SECTION, BOW, 100.0, &mut Log::default());
    store.hulls.get_mut(hull).unwrap().apply(HULL);
    for _ in 0..60 {
        assert!(store.heal_step(STEP).healed.is_empty(), "its hull is gone");
    }
}

// Ticks of `dt` seconds on a store of ships; which ships healed on each.
fn ticks(store: &mut DamageStore, count: usize, dt: f64) -> Vec<Vec<i64>> {
    (0..count).map(|_| store.heal_tick(dt, STEP).healed).collect()
}

fn fleet(ships: usize) -> DamageStore {
    let mut store = DamageStore::default();
    for k in 0..ships {
        let mut c = ship();
        c.heal = None;
        c.set_healing(-1, RATE, QUIET_S, LIMIT, STEP * (k + 1) as f64 / ships as f64);
        hurt(&mut c, BOW, 3000.0);
        store.capitals.add(c);
    }
    store
}

#[test]
fn a_fleets_steps_are_spread_over_the_ticks_and_each_ship_heals_as_much() {
    let mut store = fleet(30);
    ticks(&mut store, 660, 1.0 / 60.0);
    let healed = ticks(&mut store, 60, 1.0 / 60.0);
    for (t, who) in healed.iter().enumerate() {
        assert_eq!(who, &vec![(t % 30) as i64], "one ship a tick, each in its turn");
    }
    for (_, c) in store.capitals.iter_mut() {
        let points = c.heal.as_ref().unwrap().healed / (RATE * HULL * STEP);
        assert!((3.9..5.1).contains(&points), "{points} steps' worth");
    }
}

#[test]
fn it_heals_at_its_rate_whatever_the_ticks_length() {
    let mut store = fleet(1);
    let healed = |store: &DamageStore| store.capitals.get(0).unwrap().heal.as_ref().unwrap().healed;
    let mut now = 0.0;
    while healed(&store) == 0.0 {
        store.heal_tick(0.133, STEP);
        now += 0.133;
    }
    assert!(now > QUIET_S && now <= QUIET_S + STEP + 0.133, "healing from {now} s on");
    let before = healed(&store);
    ticks(&mut store, 1000, 0.133);
    let rate = (healed(&store) - before) / (133.0 * RATE * HULL);
    assert!((rate - 1.0).abs() < 0.005, "{rate} of its rate");
}

#[test]
fn a_hit_between_two_steps_counts_from_its_own_moment() {
    for late in 0..30 {
        let mut store = fleet(1);
        ticks(&mut store, 30 + late, 1.0 / 60.0);
        hurt(store.capitals.get_mut(0).unwrap(), BOW, 10.0);
        let first = 1 + ticks(&mut store, 700, 1.0 / 60.0).iter().position(|h| !h.is_empty()).unwrap();
        assert!((601..=630).contains(&first), "hit {late} ticks after a step it heals {first} ticks later");
    }
}

#[test]
fn a_pause_told_before_it_starts_to_heal_holds() {
    let mut c = ship();
    c.heal = None;
    c.pause_healing(false);
    assert_eq!(c.heal, None, "nothing to lift");
    c.pause_healing(true);
    c.set_healing(-1, RATE, QUIET_S, LIMIT, 0.0);
    hurt(&mut c, BOW, 1000.0);
    assert_eq!(run(&mut c, 60.0), 0.0);
    c.pause_healing(false);
    assert!(run(&mut c, STEP) > 0.0);
}
