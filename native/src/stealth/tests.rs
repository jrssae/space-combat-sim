//! The lock on stealthy ships: the four distances, who shares a lock, who gives it, how long it lasts, and what the pilot and
//! the radar are told.
use godot::builtin::{Basis, Vector3};

use super::*;
use crate::relations::NEUTRAL;
use crate::rows::{ROLE_CIVILIAN, ROLE_COMBAT};

const WARSHIP: u8 = KIND_CAPITAL;
const FIGHTER: u8 = 0;
// The sides: the Earth Alliance, its friend, the Minbari, a neutral friendly to the Earth Alliance, and an enemy of both.
const EA: u32 = 0;
const FRIEND: u32 = 1;
const MINBARI: u32 = 2;
const ONLOOKER: u32 = 3;
const SIDES: usize = 4;
const HOLD: i64 = 300;

fn table() -> Relations {
    let mut t = vec![NEUTRAL; SIDES * SIDES];
    let mut set = |a: u32, b: u32, r: u8| {
        t[a as usize * SIDES + b as usize] = r;
        t[b as usize * SIDES + a as usize] = r;
    };
    for side in 0..SIDES as u32 {
        set(side, side, FRIENDLY);
    }
    set(EA, FRIEND, FRIENDLY);
    set(EA, ONLOOKER, FRIENDLY);
    set(EA, MINBARI, HOSTILE);
    set(FRIEND, MINBARI, HOSTILE);
    Relations::new(SIDES, &t).expect("four factions")
}

struct Fleet {
    rows: Rows,
    table: Relations,
    locks: Locks,
}

impl Fleet {
    fn new() -> Self {
        let mut rows = Rows::default();
        rows.stealth.ranges_m = [[6000.0, 3000.0], [3000.0, 1200.0]];
        Self { rows, table: table(), locks: Locks::default() }
    }

    // Adds a working ship of `side`, `ahead` m along -z, and gives its row; its body is 100 plus the row unless `body` says.
    fn ship(&mut self, kind: u8, side: u32, ahead: f32, level: u8) -> usize {
        let r = self.rows.body_ids.len();
        self.rows.body_ids.push(100 + r as i64);
        self.rows.ids.push(1000 + r as i64);
        self.rows.faction_ix.push(side);
        self.rows.positions.push(Vector3::new(0.0, 0.0, -ahead));
        self.rows.bases.push(Basis::IDENTITY);
        self.rows.radii.push(if kind == WARSHIP { 400.0 } else { 6.0 });
        self.rows.kinds.push(kind);
        self.rows.flags.push(FLAG_HULL_ACTIVE);
        self.rows.is_static.push(false);
        self.rows.reach.push(500_000.0);
        self.rows.stealth.levels.push(level);
        r
    }

    // One sync's locks at `tick`.
    fn tick(&mut self, tick: i64) {
        self.locks.step(&mut self.rows, &self.table, tick, HOLD);
    }

    fn put(&mut self, r: usize, ahead: f32) {
        self.rows.positions[r] = Vector3::new(0.0, 0.0, -ahead);
    }

    fn giver(&self, target: usize, side: u32) -> Option<i64> {
        held(&self.rows, target, side).map(|l| l.giver)
    }

    fn state(&self, r: usize, j: usize) -> LockState {
        state(&self.rows, &self.table, r, j)
    }

    fn reach(&self, r: usize, j: usize) -> f64 {
        reach_to(&self.rows, &self.table, Some(r), j)
    }

    fn spotted(&self, j: usize) -> i64 {
        spotted(&self.rows, &self.table, j)
    }
}

#[test]
fn a_lock_starts_at_the_four_distances_to_the_meter() {
    for (level, kind, range) in
        [(SHARED, WARSHIP, 6000.0), (SHARED, FIGHTER, 3000.0), (SMALL, WARSHIP, 3000.0), (SMALL, FIGHTER, 1200.0)]
    {
        let mut f = Fleet::new();
        let target = f.ship(FIGHTER, MINBARI, 0.0, level);
        let r = f.ship(kind, EA, range, NONE);
        assert!(locks(&f.rows, r, target), "level {level}, kind {kind}: at {range} m");
        f.put(r, range + 1.0);
        assert!(!locks(&f.rows, r, target), "level {level}, kind {kind}: a meter past {range} m");
    }
}

#[test]
fn a_station_or_any_hull_over_fifty_meters_looks_from_a_warships_distance() {
    let mut f = Fleet::new();
    let target = f.ship(WARSHIP, MINBARI, 0.0, SHARED);
    let hauler = f.ship(FIGHTER, EA, 5900.0, NONE);
    assert!(!locks(&f.rows, hauler, target), "a fighter's hull");
    f.rows.radii[hauler] = 50.0;
    assert!(!locks(&f.rows, hauler, target), "50 m is still small");
    f.rows.radii[hauler] = 51.0;
    assert!(locks(&f.rows, hauler, target), "a freighter's");
    f.rows.radii[hauler] = 6.0;
    f.rows.roles = vec![0, ROLE_SURFACE];
    assert!(locks(&f.rows, hauler, target), "a station's");
}

#[test]
fn a_ship_without_stealth_and_a_disabled_or_dead_one_are_always_locked() {
    let mut f = Fleet::new();
    let target = f.ship(WARSHIP, MINBARI, 0.0, NONE);
    let r = f.ship(WARSHIP, EA, 90_000.0, NONE);
    assert!(locks(&f.rows, r, target), "no stealth");
    f.rows.stealth.levels.clear();
    assert!(locks(&f.rows, r, target), "a table without the column");
    for level in [SHARED, SMALL] {
        f.rows.stealth.levels = vec![level, NONE];
        f.rows.flags[target] = FLAG_HULL_ACTIVE;
        assert!(!locks(&f.rows, r, target));
        assert_eq!(f.spotted(target), 1);
        for gone in [FLAG_DISABLED, FLAG_HULK] {
            f.rows.flags[target] = FLAG_HULL_ACTIVE | gone;
            assert!(locks(&f.rows, r, target), "level {level}, flag {gone}");
            let heard = if level == SHARED { 0.0 } else { 500_000.0 };
            assert_eq!(f.reach(r, target), heard, "heard again, but a warship as quiet as any enemy's");
            assert_eq!(f.spotted(target), 0);
            assert!(!f.state(r, target).needed);
        }
    }
}

#[test]
fn a_friend_close_enough_gives_the_big_ships_lock_to_its_side_and_its_friends() {
    let mut f = Fleet::new();
    let sharlin = f.ship(WARSHIP, MINBARI, 0.0, SHARED);
    let omega = f.ship(WARSHIP, EA, 9000.0, NONE);
    let ally = f.ship(WARSHIP, FRIEND, 12_000.0, NONE);
    let scout = f.ship(FIGHTER, EA, 3100.0, NONE);
    f.tick(0);
    assert!(!locks(&f.rows, omega, sharlin) && f.rows.stealth.locks.is_empty(), "no one near");
    assert_eq!(f.state(omega, sharlin), LockState { needed: true, locked: false, giver: 0, i_give: false });
    f.put(scout, 2900.0);
    f.tick(14);
    assert!(!locks(&f.rows, omega, sharlin), "the pass runs every 15 ticks");
    f.tick(15);
    assert!(locks(&f.rows, omega, sharlin) && locks(&f.rows, ally, sharlin), "the whole side, and its friend's");
    let scout_body = f.rows.body_ids[scout];
    assert_eq!(f.state(omega, sharlin), LockState { needed: true, locked: true, giver: scout_body, i_give: false });
    assert_eq!(f.state(scout, sharlin), LockState { needed: true, locked: true, giver: scout_body, i_give: true });
    assert_eq!(f.spotted(sharlin), 2);
}

#[test]
fn a_ship_gives_the_lock_only_while_a_friend_near_the_target_has_it_through_it() {
    let mut f = Fleet::new();
    let sharlin = f.ship(WARSHIP, MINBARI, 0.0, SHARED);
    let own = f.ship(FIGHTER, EA, 2500.0, NONE);
    f.tick(0);
    assert_eq!(f.state(own, sharlin), LockState { needed: true, locked: true, giver: f.rows.body_ids[own], i_give: false }, "alone");
    let ally = f.ship(WARSHIP, EA, 20_000.0, NONE);
    f.tick(15);
    assert!(f.state(own, sharlin).i_give);
    f.put(ally, 20_001.0);
    assert!(!f.state(own, sharlin).i_give, "too far off to use it");
    f.put(ally, 6000.0);
    f.tick(30);
    assert!(!f.state(own, sharlin).i_give, "it has the lock itself");
    f.put(ally, 6001.0);
    f.tick(45);
    assert!(f.state(own, sharlin).i_give, "and lost it: it has the pilot's");
    for gone in [0, FLAG_HULL_ACTIVE | FLAG_SHELTERED, FLAG_HULL_ACTIVE | FLAG_DISABLED, FLAG_HULL_ACTIVE | FLAG_HULK] {
        f.rows.flags[ally] = gone;
        assert!(!f.state(own, sharlin).i_give, "out of play, flags {gone}");
    }
    f.rows.flags[ally] = FLAG_TIER;
    assert!(f.state(own, sharlin).i_give, "a far ship fights too");
    f.rows.roles = vec![0, 0, crate::rows::ROLE_CIVILIAN];
    assert!(!f.state(own, sharlin).i_give, "a freighter does not");
    f.rows.roles.clear();
    for (side, uses) in [(FRIEND, true), (ONLOOKER, false), (MINBARI, false)] {
        f.rows.faction_ix[ally] = side;
        f.tick(60);
        assert_eq!(f.state(own, sharlin).i_give, uses, "side {side}");
    }
}

#[test]
fn a_small_ships_lock_is_each_ships_own() {
    let mut f = Fleet::new();
    let nial = f.ship(FIGHTER, MINBARI, 0.0, SMALL);
    let omega = f.ship(WARSHIP, EA, 3100.0, NONE);
    let fury = f.ship(FIGHTER, EA, 1100.0, NONE);
    f.tick(0);
    assert!(locks(&f.rows, fury, nial) && !locks(&f.rows, omega, nial));
    assert!(f.rows.stealth.locks.is_empty(), "nothing is shared");
    assert!(!f.state(fury, nial).i_give);
    assert_eq!(f.spotted(nial), 2, "one enemy has it");
    f.put(fury, 1300.0);
    assert_eq!(f.spotted(nial), 1);
}

#[test]
fn a_neutral_friend_a_wreck_and_a_sheltered_ship_give_nothing() {
    let mut f = Fleet::new();
    let sharlin = f.ship(WARSHIP, MINBARI, 0.0, SHARED);
    let omega = f.ship(WARSHIP, EA, 9000.0, NONE);
    let near = f.ship(WARSHIP, ONLOOKER, 500.0, NONE);
    f.tick(0);
    assert!(!locks(&f.rows, omega, sharlin), "a friend that is no enemy of the ship tells no one");
    assert!(!f.state(near, sharlin).needed, "and needs no lock itself");
    assert_eq!(f.reach(near, sharlin), STRANGER_M, "it hears the ship as far as its sensors see");
    f.rows.faction_ix[near] = EA;
    for gone in [FLAG_HULK, FLAG_DISABLED, FLAG_SHELTERED] {
        f.rows.flags[near] = FLAG_HULL_ACTIVE | gone;
        f.tick(15);
        assert!(!locks(&f.rows, omega, sharlin), "flag {gone}");
    }
    f.rows.flags[near] = 0;
    f.tick(30);
    assert!(!locks(&f.rows, omega, sharlin), "a destroyed hull");
    f.rows.flags[near] = FLAG_TIER;
    f.tick(45);
    assert!(locks(&f.rows, omega, sharlin), "a far ship gives it as a near one does");
}

#[test]
fn a_side_keeps_its_giver_then_takes_the_nearest_ties_to_the_lower_body() {
    let mut f = Fleet::new();
    let sharlin = f.ship(WARSHIP, MINBARI, 0.0, SHARED);
    let a = f.ship(WARSHIP, EA, 5000.0, NONE);
    let b = f.ship(WARSHIP, EA, 4000.0, NONE);
    let c = f.ship(WARSHIP, FRIEND, 4000.0, NONE);
    let body = |f: &Fleet, r: usize| Some(f.rows.body_ids[r]);
    f.tick(0);
    assert_eq!(f.giver(sharlin, EA), body(&f, b), "the nearest, the lower body of two as near");
    f.put(a, 1000.0);
    f.tick(15);
    assert_eq!(f.giver(sharlin, EA), body(&f, b), "a nearer one does not take over");
    f.put(b, 7000.0);
    f.tick(30);
    assert_eq!(f.giver(sharlin, EA), body(&f, a), "until the first has it no more");
    f.put(a, 7000.0);
    f.tick(45);
    assert_eq!(f.giver(sharlin, EA), body(&f, c), "a friend's ship does as well");
}

#[test]
fn a_lock_no_one_has_lasts_its_time_and_not_a_tick_more() {
    let mut f = Fleet::new();
    let sharlin = f.ship(WARSHIP, MINBARI, 0.0, SHARED);
    let omega = f.ship(WARSHIP, EA, 9000.0, NONE);
    let scout = f.ship(FIGHTER, EA, 2000.0, NONE);
    f.tick(30);
    f.put(scout, 8000.0);
    for tick in 31..=330 {
        f.tick(tick);
        assert!(locks(&f.rows, omega, sharlin), "tick {tick}");
    }
    assert_eq!(f.state(omega, sharlin), LockState { needed: true, locked: true, giver: 0, i_give: false });
    assert_eq!(f.spotted(sharlin), 2);
    f.tick(331);
    assert!(!locks(&f.rows, omega, sharlin), "5 s after the last tick someone had it");
    f.put(scout, 2000.0);
    f.tick(345);
    f.tick(20);
    assert!(!locks(&f.rows, omega, sharlin), "a clock set back forgets it");
}

#[test]
fn a_lock_ends_at_once_with_its_ship() {
    let mut f = Fleet::new();
    let sharlin = f.ship(WARSHIP, MINBARI, 0.0, SHARED);
    let omega = f.ship(WARSHIP, EA, 9000.0, NONE);
    f.ship(FIGHTER, EA, 2000.0, NONE);
    f.tick(0);
    assert!(locks(&f.rows, omega, sharlin));
    f.rows.flags[sharlin] |= FLAG_DISABLED;
    f.tick(1);
    assert!(f.rows.stealth.locks.is_empty());
    f.rows.flags[sharlin] = FLAG_HULL_ACTIVE;
    f.tick(2);
    assert!(!locks(&f.rows, omega, sharlin), "a ship back in play starts hidden");
}

#[test]
fn a_hostile_stealthy_ship_is_silent_until_it_is_locked_and_then_only_named() {
    let mut f = Fleet::new();
    let sharlin = f.ship(WARSHIP, MINBARI, 0.0, SHARED);
    let omega = f.ship(WARSHIP, EA, 6100.0, NONE);
    let kin = f.ship(WARSHIP, MINBARI, 90_000.0, NONE);
    assert_eq!(f.reach(omega, sharlin), 0.0);
    assert_eq!(f.reach(kin, sharlin), 500_000.0, "its own side hears it");
    assert_eq!(f.reach(omega, kin), 500_000.0, "a ship without stealth is heard");
    assert_eq!(reach_to(&f.rows, &f.table, None, sharlin), 500_000.0, "no observer, nothing hidden");
    f.put(omega, 5900.0);
    assert_eq!(f.reach(omega, sharlin), NAMED_M);
}

#[test]
fn a_hostile_warship_is_silent_until_it_is_near_enough_to_tell_and_needs_no_lock() {
    let mut f = Fleet::new();
    let carrier = f.ship(WARSHIP, MINBARI, 0.0, QUIET);
    let pilot = f.ship(FIGHTER, EA, 7501.0, NONE);
    let onlooker = f.ship(WARSHIP, ONLOOKER, 9000.0, NONE);
    let kin = f.ship(WARSHIP, MINBARI, 90_000.0, NONE);
    assert_eq!(f.reach(pilot, carrier), 0.0);
    assert_eq!([f.reach(onlooker, carrier), f.reach(kin, carrier)], [STRANGER_M, 500_000.0], "all but its enemies hear it");
    assert!(locks(&f.rows, pilot, carrier) && !hides(&f.rows, &f.table, pilot, carrier));
    assert_eq!((level(&f.rows, carrier), f.spotted(carrier)), (NONE, 0), "it has no stealth");
    f.put(pilot, 7500.0);
    assert_eq!(f.reach(pilot, carrier), NAMED_M);
    f.put(pilot, 9000.0);
    f.rows.roles.resize(f.rows.body_ids.len(), ROLE_COMBAT);
    f.rows.roles[carrier] = ROLE_CIVILIAN;
    assert_eq!(f.reach(pilot, carrier), 500_000.0, "a civilian hull keeps its transponder on");
}

#[test]
fn a_ship_with_better_eyes_tells_a_hostile_warship_from_farther_and_only_that_ship() {
    let mut f = Fleet::new();
    let carrier = f.ship(WARSHIP, MINBARI, 0.0, QUIET);
    let hidden = f.ship(WARSHIP, MINBARI, 0.0, SHARED);
    let flagship = f.ship(WARSHIP, EA, 15_001.0, NONE);
    let wingman = f.ship(WARSHIP, EA, 14_999.0, NONE);
    f.rows.stealth.sights = vec![(f.rows.body_ids[flagship], 15_000.0)];
    assert_eq!([f.reach(flagship, carrier), f.reach(wingman, carrier)], [0.0, 0.0]);
    f.put(flagship, 15_000.0);
    assert_eq!([f.reach(flagship, carrier), f.reach(wingman, carrier)], [NAMED_M, 0.0]);
    assert_eq!(f.reach(flagship, hidden), 0.0, "a stealthy ship keeps its own distances");
}

#[test]
fn a_friend_hears_a_warship_as_far_as_it_broadcasts_and_a_stranger_as_far_as_the_sensors_see() {
    let mut f = Fleet::new();
    let quiet = f.ship(WARSHIP, EA, 0.0, QUIET);
    let stealthy = f.ship(WARSHIP, EA, 0.0, SHARED);
    let open = f.ship(WARSHIP, EA, 0.0, NONE);
    let kin = f.ship(FIGHTER, EA, 90_000.0, NONE);
    let ally = f.ship(FIGHTER, ONLOOKER, 90_000.0, NONE);
    let stranger = f.ship(FIGHTER, MINBARI, 90_000.0, NONE);
    f.table = {
        let mut t = vec![NEUTRAL; SIDES * SIDES];
        for (a, b) in [(EA, EA), (EA, ONLOOKER), (ONLOOKER, EA)] {
            t[a as usize * SIDES + b as usize] = FRIENDLY;
        }
        Relations::new(SIDES, &t).expect("four factions")
    };
    for warship in [quiet, stealthy] {
        assert_eq!([f.reach(kin, warship), f.reach(ally, warship)], [500_000.0; 2], "its own side and a friend");
        assert_eq!(f.reach(stranger, warship), STRANGER_M, "a stranger");
    }
    assert_eq!(f.reach(stranger, open), 500_000.0, "one told to keep its transponder on is heard by all");
    f.rows.reach[quiet] = 9000.0;
    assert_eq!(f.reach(stranger, quiet), 9000.0, "never farther than it broadcasts");
    f.rows.roles.resize(f.rows.body_ids.len(), ROLE_COMBAT);
    f.rows.roles[quiet] = ROLE_CIVILIAN;
    f.rows.reach[quiet] = 25_000.0;
    assert_eq!(f.reach(stranger, quiet), 25_000.0, "a civilian hull by its own broadcast");
}

#[test]
fn only_a_hostile_without_a_lock_is_kept_from_aiming() {
    let mut f = Fleet::new();
    let hidden = f.ship(WARSHIP, MINBARI, 0.0, SHARED);
    let far = f.ship(WARSHIP, EA, 6500.0, NONE);
    let near = f.ship(WARSHIP, EA, 5900.0, NONE);
    let onlooker = f.ship(WARSHIP, ONLOOKER, 9000.0, NONE);
    let seen = |r| hides(&f.rows, &f.table, r, hidden);
    assert_eq!([seen(far), seen(near), seen(onlooker)], [true, false, false]);
    assert!(!hides(&f.rows, &f.table, hidden, far), "no stealth, nothing hidden");
}

#[test]
fn a_round_homes_with_its_sides_lock_its_shooters_or_near_the_hull() {
    let mut f = Fleet::new();
    f.rows.stealth.home_m = 1000.0;
    let hidden = f.ship(WARSHIP, MINBARI, 0.0, SHARED);
    let shooter = f.ship(WARSHIP, EA, 6500.0, NONE);
    let at = |ahead: f32| Vector3::new(0.0, 0.0, -ahead);
    let homes = |f: &Fleet, shooter, ahead| guides(&f.rows, shooter, EA, at(ahead), hidden);
    assert!(!homes(&f, Some(shooter), 3000.0) && !homes(&f, None, 1401.0));
    assert!(homes(&f, None, 1399.0), "a kilometer off its 400 m hull");
    f.rows.positions[shooter] = at(5900.0);
    assert!(homes(&f, Some(shooter), 5000.0) && !homes(&f, None, 5000.0));
    f.tick(0);
    assert!(homes(&f, None, 5000.0), "the side has the lock");
    assert!(guides(&f.rows, None, EA, at(90_000.0), shooter), "a plain ship");
}

#[test]
fn a_warship_that_needs_its_own_lock_stands_off_inside_its_distance() {
    let mut f = Fleet::new();
    f.rows.stealth.close_share = 0.9;
    let hidden = f.ship(WARSHIP, MINBARI, 0.0, SHARED);
    let small = f.ship(FIGHTER, MINBARI, 0.0, SMALL);
    let giver = f.ship(WARSHIP, EA, 5400.0, NONE);
    let gunner = f.ship(WARSHIP, EA, 9000.0, NONE);
    let off = |f: &Fleet, r, j| stand_off_m(&f.rows, r, j);
    assert_eq!([off(&f, giver, hidden), off(&f, gunner, hidden)], [5400.0, 5400.0], "no one has the lock: both come");
    f.tick(0);
    assert_eq!([off(&f, giver, hidden), off(&f, gunner, hidden)], [5400.0, f64::INFINITY], "one gives it, the other needs none of its own");
    assert_eq!(off(&f, gunner, small), 2700.0, "a small ship's lock is each ship's own");
    assert_eq!(off(&f, hidden, gunner), f64::INFINITY);
}

#[test]
fn a_copy_of_the_rows_brings_the_locks() {
    let mut f = Fleet::new();
    let sharlin = f.ship(WARSHIP, MINBARI, 0.0, SHARED);
    let omega = f.ship(WARSHIP, EA, 9000.0, NONE);
    f.ship(FIGHTER, EA, 2000.0, NONE);
    f.tick(0);
    let mut copy = Rows::default();
    copy.clone_from(&f.rows);
    assert!(locks(&copy, omega, sharlin), "the brains' snapshot");
    copy.clear();
    assert!(copy.stealth.levels.is_empty() && copy.stealth.locks.is_empty());
}

// A readout, not a gate: `cargo test --release stealth_cost -- --ignored --nocapture`.
#[test]
#[ignore = "a measurement"]
fn stealth_cost() {
    let mut f = Fleet::new();
    for r in 0..1000 {
        let stealthy = r % 10 == 0;
        let side = if stealthy { MINBARI } else if r % 3 == 0 { FRIEND } else { EA };
        let ahead = ((r * 7919) % 40_000) as f32;
        let kind = if r % 5 == 0 { WARSHIP } else { FIGHTER };
        f.ship(kind, side, ahead, if stealthy { SHARED } else { NONE });
    }
    let mut ticks: Vec<f64> = Vec::new();
    for tick in 0..6000 {
        let started = std::time::Instant::now();
        f.tick(tick);
        ticks.push(started.elapsed().as_secs_f64() * 1e6);
    }
    let mean = ticks.iter().sum::<f64>() / ticks.len() as f64;
    ticks.sort_by(f64::total_cmp);
    println!("mean {mean:.1} us, median {:.1}, 99% {:.1}, worst {:.1}; {} locks", ticks[3000], ticks[5940], ticks[5999],
        f.rows.stealth.locks.len());
}
