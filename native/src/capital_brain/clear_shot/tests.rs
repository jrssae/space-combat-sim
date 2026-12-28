// A capital's move for a clear shot (Q239): when it moves, where to, and by a simple model of its helm that it gets there, that
// two ships do not dance, and that nothing else moves it (test builds only, outside the kernel's engine-free guard).
use std::collections::HashMap;
use std::sync::Arc;

use super::*;
use crate::brain_maths::Capability;
use crate::capital_brain::{BrainMount, BrainPoint, Doctrine, Entry, MODE_HELD, POINT_SECTION, ROLE_AC, STATE_ENGAGE, Status, think_all};
use crate::capital_helm::{Helm, command};
use crate::kernels::contact::{Grid, sorted_cells_into};
use crate::relations::{FRIENDLY, HOSTILE, Relations};
use crate::rows::{FLAG_RIGID, ROLE_SURFACE};
use crate::surface::from_packed;

pub(in crate::capital_brain) const OURS: u32 = 0;
pub(in crate::capital_brain) const THEIRS: u32 = 1;
const PERIOD: i64 = 12;

pub(in crate::capital_brain) fn v(x: f32, y: f32, z: f32) -> Vector3 {
    Vector3::new(x, y, z)
}

// A 400 m hull, 60 m wide and high, that brakes on its retros: turns by 2 degrees a second, 1 m/s2 aside.
pub(in crate::capital_brain) fn ship(body: i64, bow_on: bool) -> CapitalSpec {
    let gun = |at: Vector3, axis: Vector3| BrainMount {
        at,
        aim: at,
        axis,
        cos_half: 0.0,
        dps: 10.0,
        range_m: 6000.0,
        kind: 0,
        role: ROLE_AC,
        works: true,
        dry: false,
    };
    let guns = if bow_on {
        vec![BrainMount { cos_half: 1.0, ..gun(v(0.0, 0.0, -180.0), v(0.0, 0.0, -1.0)) }]
    } else {
        [-150.0, 0.0, 150.0].iter().flat_map(|&z| [gun(v(31.0, 0.0, z), v(1.0, 0.0, 0.0)), gun(v(-31.0, 0.0, z), v(-1.0, 0.0, 0.0))]).collect()
    };
    CapitalSpec {
        body,
        helm: HelmSpec {
            gravitic: false,
            retros: true,
            weak_retros: false,
            cap: Capability {
                a_main: 3.0,
                a_retro: 1.5,
                a_rcs_x: 1.0,
                a_rcs_y: 1.0,
                rate_max: v(0.035, 0.035, 0.035),
                alpha_max: v(0.01, 0.01, 0.01),
            },
        },
        hull_max: 30000.0,
        value: 2.0,
        doctrine: Doctrine::default(),
        carrier: false,
        bow_on,
        civilian: false,
        hunts_m: 0.0,
        mounts: guns,
        points: vec![BrainPoint { at: ZERO, aim: ZERO, kind: POINT_SECTION, works: true, half: v(30.0, 30.0, 200.0) }],
        solid: false,
    }
}

// A sky of capitals and stations: each `(body, place, faction, half extents)`; those in `job` have a brain.
pub(in crate::capital_brain) struct Sky {
    pub(in crate::capital_brain) rows: Rows,
    pub(in crate::capital_brain) job: CapitalJob,
    /// Its ships turn and push as their helms tell them, else each takes its course at once and lies as it did.
    pub(in crate::capital_brain) helms: bool,
}

impl Sky {
    pub(in crate::capital_brain) fn new(hulls: &[(i64, Vector3, u32, [f64; 3])], brains: &[CapitalSpec]) -> Sky {
        let mut rows = Rows::default();
        let mut surfaces = HashMap::new();
        for &(body, at, faction, half) in hulls {
            rows.body_ids.push(body);
            rows.ids.push(body);
            rows.faction_ix.push(faction);
            rows.positions.push(at);
            rows.velocities.push(ZERO);
            rows.bases.push(Basis::IDENTITY);
            rows.angular.push(ZERO);
            rows.radii.push((half[0] * half[0] + half[1] * half[1] + half[2] * half[2]).sqrt());
            rows.kinds.push(1);
            rows.flags.push(FLAG_RIGID | FLAG_HULL_ACTIVE);
            rows.hull_ids.push(body + 1000);
            rows.handles.push(body);
            rows.rigid.push(half == SHIP || half == LONG);
            rows.is_static.push(false);
            rows.is_mine.push(false);
            rows.hull_fraction.push(1.0);
            rows.target_ids.push(-1);
            rows.reach.push(0.0);
            rows.name_ids.push(0);
            rows.roles.push(ROLE_SURFACE);
            let packed = [0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, half[0], half[1], half[2]];
            surfaces.insert(body, Arc::new(from_packed(&packed, 0.0)));
        }
        rows.node_count = hulls.len();
        rows.surfaces = Some(Arc::new(surfaces));
        rows.id_rows = rows.ids.iter().enumerate().map(|(r, &id)| (id, r as u32)).collect();
        rows.id_rows.sort();
        let entries = brains
            .iter()
            .enumerate()
            .map(|(k, spec)| Entry {
                stamp: 1,
                ordinal: k as i64,
                spec: Arc::new(spec.clone()),
                status: Status { engines_live: 1, engines_total: 1, ..Default::default() },
                helm: Helm::default(),
                ..Default::default()
            })
            .collect();
        Sky { rows, job: CapitalJob { entries, relations: Arc::new(Relations::new(2, &[FRIENDLY, HOSTILE, HOSTILE, FRIENDLY]).expect("two sides at war")), friendly_fire: true, ..Default::default() }, helms: false }
    }

    // A rock of `radius` at `at`.
    pub(in crate::capital_brain) fn rock(&mut self, at: Vector3, radius: f64) {
        let rows = &mut self.rows;
        let id = 900 + rows.ids.len() as i64;
        rows.body_ids.push(id);
        rows.ids.push(id);
        rows.faction_ix.push(OURS);
        rows.positions.push(at);
        rows.velocities.push(ZERO);
        rows.bases.push(Basis::IDENTITY);
        rows.angular.push(ZERO);
        rows.radii.push(radius);
        rows.kinds.push(5);
        rows.flags.push(FLAG_HULL_ACTIVE);
        rows.hull_ids.push(id + 1000);
        rows.handles.push(id);
        rows.rigid.push(false);
        rows.is_static.push(true);
        rows.is_mine.push(false);
        rows.hull_fraction.push(-1.0);
        rows.target_ids.push(-1);
        rows.reach.push(0.0);
        rows.name_ids.push(0);
        rows.roles.push(0);
    }

    // Flies `seconds`: every brain on its beat, each ship onto its course at once within its thrust, its facing let be.
    pub(in crate::capital_brain) fn fly(&mut self, seconds: f64) {
        self.rows.index_ids();
        // As in the game, only ships and stations are found by their body: a rock has none.
        let row = |rows: &Rows, body: i64| rows.body_ids.iter().position(|&b| b == body).filter(|&r| !rows.is_static[r]).map_or(-1, |r| r as i64);
        for _ in 0..(seconds * 60.0) as i64 {
            let rows = &self.rows;
            let mut grid = Grid { cell_m: 5000.0, max_static_radius: 200.0, ..Default::default() };
            // Only a beat's thinks read it.
            if self.job.entries.iter().any(|e| (e.age + e.ordinal).rem_euclid(PERIOD) == 0) {
                sorted_cells_into(&rows.positions, grid.cell_m, &mut grid.cells);
            }
            think_all(&mut self.job, rows, |b| row(rows, b), [0.0; 3], &grid);
            for a in std::mem::take(&mut self.job.answers) {
                let Some(e) = self.job.entries.iter_mut().find(|e| e.spec.body == a.body) else { continue };
                e.memory = a.memory;
                if let Some(c) = a.helm {
                    (e.helm.heading, e.helm.velocity, e.helm.steady) = (c.heading, c.velocity, c.steady);
                }
                e.helm.detour = a.detour.map(|c| (c.heading, c.velocity));
            }
            for e in &mut self.job.entries {
                e.age += 1;
                let r = row(&self.rows, e.spec.body) as usize;
                if self.helms {
                    steer(&mut self.rows, r, &e.spec.helm, &mut e.helm);
                    continue;
                }
                let wish = sub(e.helm.detour.map_or(e.helm.velocity, |d| d.1), self.rows.velocities[r]);
                let most = 1.0 / 60.0;
                let step = if length(wish) > most { scale(normalized(wish), most) } else { wish };
                self.rows.velocities[r] = add(self.rows.velocities[r], step);
                self.rows.positions[r] = add(self.rows.positions[r], scale(self.rows.velocities[r], 1.0 / 60.0));
            }
            for r in 0..self.rows.positions.len() {
                if self.job.entry_of(self.rows.body_ids[r]).is_none() {
                    self.rows.positions[r] = add(self.rows.positions[r], scale(self.rows.velocities[r], 1.0 / 60.0));
                }
            }
        }
    }

    // Flies `seconds` on the helms as they are, no brain thinking.
    pub(in crate::capital_brain) fn drift(&mut self, seconds: f64) {
        for _ in 0..(seconds * 60.0) as i64 {
            for e in &mut self.job.entries {
                let r = self.rows.body_ids.iter().position(|&b| b == e.spec.body).unwrap();
                steer(&mut self.rows, r, &e.spec.helm, &mut e.helm);
            }
        }
    }

    pub(in crate::capital_brain) fn at(&self, body: i64) -> Vector3 {
        self.rows.positions[self.rows.body_ids.iter().position(|&b| b == body).unwrap()]
    }

    fn shot(&self, k: usize) -> ClearShot {
        self.job.entries[k].memory.clear
    }

    // Whether hull `body` crosses the line between two others' middles.
    fn between(&self, body: i64, from: i64, to: i64) -> bool {
        let r = self.rows.body_ids.iter().position(|&b| b == body).unwrap();
        enters(&self.rows, r, self.at(from), self.at(to), CLEARANCE_M)
    }
}

// One tick of the ship at row `r` on its helm: its hull turns and its engines push as its numbers allow.
fn steer(rows: &mut Rows, r: usize, spec: &HelmSpec, helm: &mut Helm) {
    const TICK_S: f32 = 1.0 / 60.0;
    let (cmd, cap, basis) = (command(spec, helm, &rows.bases[r], rows.velocities[r]), &spec.cap, rows.bases[r]);
    let wish = Vector3::new(cmd.rot.x * cap.rate_max.x, -cmd.rot.y * cap.rate_max.y, -cmd.rot.z * cap.rate_max.z);
    let off = sub(xform(&basis, wish), rows.angular[r]);
    let most = cap.alpha_max.x * TICK_S;
    rows.angular[r] = add(rows.angular[r], if length(off) > most { scale(normalized(off), most) } else { off });
    let push = v(
        cmd.strafe_x * cap.a_rcs_x as f32,
        cmd.strafe_y * cap.a_rcs_y as f32,
        (cmd.retro_left * cap.a_retro - cmd.main_left * cap.a_main) as f32,
    );
    rows.velocities[r] = add(rows.velocities[r], scale(xform(&basis, push), TICK_S));
    rows.positions[r] = add(rows.positions[r], scale(rows.velocities[r], TICK_S));
    let turn = length(rows.angular[r]) * TICK_S;
    if turn > 0.0 {
        let axis = normalized(rows.angular[r]);
        let col = |c: Vector3| rotated(c, axis, turn);
        rows.bases[r] = Basis::from_cols(col(col_a(&basis)), col(col_b(&basis)), col(col_c(&basis)));
    }
}

pub(in crate::capital_brain) const SHIP: [f64; 3] = [30.0, 30.0, 200.0];
/// An Omega's size, 1.7 km long.
pub(in crate::capital_brain) const LONG: [f64; 3] = [136.0, 300.0, 857.0];
const STATION: [f64; 3] = [400.0, 400.0, 2500.0];

// Ours at the origin, its foe 4.2 km off its bow (its holding range) or its flank, and between them a hull of `half`.
fn blocked(bow_on: bool, half: [f64; 3]) -> Sky {
    let way = if bow_on { v(0.0, 0.0, -1.0) } else { v(1.0, 0.0, 0.0) };
    Sky::new(&[(1, ZERO, OURS, SHIP), (2, scale(way, 4200.0), THEIRS, SHIP), (3, scale(way, 2100.0), OURS, half)], &[ship(1, bow_on)])
}

#[test]
fn with_nobody_in_its_line_it_does_not_move() {
    let mut sky = blocked(false, SHIP);
    sky.rows.positions[2] = v(2100.0, 400.0, 0.0);
    sky.fly(60.0);
    assert_eq!(sky.shot(0).tries, 0);
    assert!(length(sky.at(1)) < 1.0, "{:?}", sky.at(1));
    assert_eq!(sky.job.entries[0].memory.state, STATE_ENGAGE);
}

#[test]
fn a_friend_in_its_line_a_few_seconds_has_it_slip_aside_and_stay() {
    for bow_on in [false, true] {
        let mut sky = blocked(bow_on, SHIP);
        sky.fly(2.8);
        assert_eq!(sky.shot(0).left_m, 0.0, "not at once");
        sky.fly(57.2);
        assert!(!sky.between(3, 1, 2), "bow on {bow_on}: clear within a minute, at {:?}", sky.at(1));
        let there = sky.at(1);
        assert!(length(there) < 420.0, "no further than it needs: {there:?}");
        sky.fly(120.0);
        assert!(length(sub(sky.at(1), there)) < 30.0 && sky.shot(0).tries <= 1, "and it stays there: {:?}", sky.at(1));
        let range = length(sub(sky.at(2), sky.at(1)));
        assert!((range - 4200.0).abs() < 60.0, "its range holds: {range}");
    }
}

#[test]
fn it_climbs_past_a_station_it_cannot_go_round() {
    let mut sky = blocked(true, [2500.0, 400.0, 400.0]);
    sky.fly(120.0);
    assert!(!sky.between(3, 1, 2), "{:?}", sky.at(1));
    assert!(sky.at(1).y.abs() > 800.0, "{:?}", sky.at(1));
}

#[test]
fn a_hostile_hull_a_wreck_and_a_ship_on_orders_are_no_reason() {
    let mut sky = blocked(false, SHIP);
    sky.rows.flags[2] |= FLAG_HULK;
    sky.fly(20.0);
    assert_eq!(sky.shot(0), ClearShot { clear: sky.shot(0).clear, ..Default::default() }, "a wreck holds no gun");
    let mut sky = blocked(false, STATION);
    sky.job.entries[0].status.mode = MODE_HELD;
    sky.fly(20.0);
    assert_eq!(sky.shot(0), ClearShot::default(), "its orders come first");
    let mut sky = blocked(false, STATION);
    sky.job.tuning.clear_shot_most_m = 0.0;
    sky.fly(20.0);
    assert_eq!(sky.shot(0), ClearShot::default(), "switched off");
    let mut sky = blocked(false, STATION);
    sky.job.friendly_fire = false;
    sky.fly(20.0);
    assert_eq!(sky.shot(0), ClearShot::default(), "its guns hold for nobody");
}

#[test]
fn a_withdrawing_ship_makes_no_move() {
    let mut sky = blocked(false, STATION);
    sky.fly(10.0);
    assert!(sky.shot(0).left_m > 0.0);
    sky.rows.hull_fraction[0] = 0.1;
    sky.fly(0.5);
    assert_eq!(sky.shot(0), ClearShot::default());
}

#[test]
fn it_goes_the_way_no_hull_and_no_rock_stands_in() {
    // Friends close above and below, a rock ahead: only astern is free.
    let mut sky = blocked(false, SHIP);
    let hull = |sky: &mut Sky, y: f32| {
        let extra = Sky::new(&[(4 + i64::from(y > 0.0), v(0.0, y, 0.0), OURS, SHIP)], &[]);
        let r = &mut sky.rows;
        r.body_ids.push(extra.rows.body_ids[0]);
        r.ids.push(extra.rows.ids[0]);
        r.faction_ix.push(OURS);
        r.positions.push(extra.rows.positions[0]);
        r.velocities.push(ZERO);
        r.bases.push(Basis::IDENTITY);
        r.angular.push(ZERO);
        r.radii.push(extra.rows.radii[0]);
        r.kinds.push(1);
        r.flags.push(FLAG_RIGID | FLAG_HULL_ACTIVE);
        r.hull_ids.push(0);
        r.handles.push(0);
        r.rigid.push(true);
        r.is_static.push(false);
        r.is_mine.push(false);
        r.hull_fraction.push(1.0);
        r.target_ids.push(-1);
        r.reach.push(0.0);
        r.name_ids.push(0);
        r.roles.push(ROLE_SURFACE);
        let mut all: HashMap<i64, Arc<crate::rows::Surface>> = (**r.surfaces.as_ref().unwrap()).clone();
        all.extend(extra.rows.surfaces.as_ref().unwrap().iter().map(|(&k, s)| (k, s.clone())));
        r.surfaces = Some(Arc::new(all));
    };
    hull(&mut sky, 220.0);
    hull(&mut sky, -220.0);
    sky.rock(v(0.0, 0.0, -500.0), 100.0);
    sky.fly(60.0);
    assert!(sky.at(1).z > 150.0, "{:?}", sky.at(1));
    assert!(!sky.between(3, 1, 2));
}

#[test]
fn of_ships_in_a_row_each_finds_its_own_line_and_they_settle() {
    // Four abreast, their foe abeam: each stands in the next one's way.
    let row = |k: i64| (k, v(450.0 * k as f32, 0.0, 0.0), OURS, SHIP);
    let specs: Vec<CapitalSpec> = (1..=4).map(|k| ship(k, false)).collect();
    let mut sky = Sky::new(&[row(1), row(2), row(3), row(4), (9, v(5000.0, 0.0, 0.0), THEIRS, SHIP)], &specs);
    sky.job.tuning.arrive_s = 1.0e9; // each keeps its own range, or all would end up in one place
    let mut nearest = f32::INFINITY;
    for _ in 0..180 {
        sky.fly(1.0);
        for a in 1..=4 {
            for b in 1..a {
                nearest = nearest.min(length(sub(sky.at(a), sky.at(b))));
            }
        }
    }
    for a in 1..=4 {
        assert!((1..=4).all(|b| a == b || !sky.between(b, a, 9)), "ship {a} at {:?}", sky.at(a));
    }
    assert!(nearest > 150.0, "none comes near another: {nearest}");
    let tries: Vec<u8> = (0..4).map(|k| sky.shot(k).tries).collect();
    let places: Vec<Vector3> = (1..=4).map(|k| sky.at(k)).collect();
    sky.fly(120.0);
    for k in 0..4 {
        assert!(length(sub(sky.at(k as i64 + 1), places[k])) < 60.0, "ship {} moves on", k + 1);
        assert!(sky.shot(k).tries <= tries[k].max(1));
    }
}

#[test]
fn two_firing_through_each_other_do_not_swap_places_for_ever() {
    let mut sky = Sky::new(
        &[(1, ZERO, OURS, SHIP), (2, v(700.0, 0.0, 0.0), OURS, SHIP), (8, v(4200.0, 0.0, 0.0), THEIRS, SHIP), (9, v(-3500.0, 0.0, 0.0), THEIRS, SHIP)],
        &[ship(1, false), ship(2, false)],
    );
    for (k, foe) in [(0, 8), (1, 9)] {
        sky.job.entries[k].status.ordered = foe;
    }
    let mut way = 0.0;
    for _ in 0..240 {
        let was = [sky.at(1), sky.at(2)];
        sky.fly(1.0);
        way += length(sub(sky.at(1), was[0])) + length(sub(sky.at(2), was[1]));
    }
    assert!(!sky.between(2, 1, 8) && !sky.between(1, 2, 9), "{:?} {:?}", sky.at(1), sky.at(2));
    assert!(way < 700.0, "they flew {way} m in all");
}

#[test]
fn it_swings_out_past_a_broad_station_and_lies_still_there() {
    // Its corners reach past the ring round its target the ship holds its range on.
    let mut sky = blocked(false, [900.0, 2600.0, 2600.0]);
    sky.rows.positions[2] = v(1300.0, 0.0, 0.0);
    sky.rows.positions[0] = v(-600.0, 0.0, 0.0);
    let (mut widest, mut nearest) = (0.0f32, f32::INFINITY);
    for _ in 0..400 {
        sky.fly(1.0);
        widest = widest.max(length(sub(sky.at(1), sky.at(2))));
        let off = sub(sky.at(1), sky.at(3));
        nearest = nearest.min((off.x.abs() - 900.0).max(off.y.abs() - 2600.0).max(off.z.abs() - 2600.0));
    }
    assert!(!sky.between(3, 1, 2), "{:?}", sky.at(1));
    assert!(nearest > 30.0, "it keeps off the station: {nearest}");
    assert!(widest < 8500.0, "and does not wander off: {widest}");
    let there = sky.at(1);
    sky.fly(60.0);
    assert!(length(sub(sky.at(1), there)) < 60.0, "it stays there");
}

#[test]
fn a_line_that_clears_by_itself_is_waited_for() {
    let mut sky = blocked(false, SHIP);
    sky.rows.velocities[2] = v(0.0, 0.0, 30.0);
    sky.fly(15.0);
    assert_eq!((sky.shot(0).tries, sky.shot(0).left_m), (0, 0.0));
    assert!(!sky.between(3, 1, 2));
}

#[test]
fn one_nose_to_nose_with_a_friend_backs_off_until_it_can_turn_past() {
    // Bow on, its nose 40 m off a long hull across its way: no room to turn, nor to slide along it.
    let mut sky = blocked(true, [600.0, 60.0, 60.0]);
    sky.rows.rigid[2] = true;
    sky.rows.positions[2] = v(0.0, 0.0, -300.0);
    sky.rows.positions[1] = v(0.0, 0.0, -4100.0);
    let mut furthest = 0.0f32;
    for _ in 0..180 {
        sky.fly(1.0);
        furthest = furthest.max(length(sub(sky.at(1), sky.at(2))));
    }
    assert!(!sky.between(3, 1, 2), "{:?}", sky.at(1));
    assert!(furthest < 6000.0, "never beyond its guns: {furthest}");
}

#[test]
fn a_friend_on_its_move_is_let_past() {
    // Theirs is 6 km off its own bow: it closes in, but not into the one that crosses its way.
    let mut sky = Sky::new(
        &[(1, ZERO, OURS, SHIP), (2, v(0.0, 0.0, -6000.0), THEIRS, SHIP), (3, v(-65.0, 0.0, -700.0), OURS, SHIP), (4, v(0.0, 0.0, 6000.0), THEIRS, SHIP)],
        &[ship(1, true), ship(3, true)],
    );
    sky.job.entries[0].status.ordered = 2;
    sky.fly(0.4);
    let going = |sky: &Sky| sky.job.entries[0].helm.velocity.z;
    assert!(going(&sky) < -5.0, "nobody in its way: {}", going(&sky));
    let foe = sky.job.entries[1].memory.target;
    assert!(foe != 0);
    let asked = |sky: &Sky| {
        let mut memory = sky.job.entries[0].memory.clone();
        step(&sky.job, 0, &sky.rows, &|b: i64| b - 1, 0, 1, v(0.0, 0.0, -1.0), &mut memory, 0.2).map(|s| s.closing)
    };
    assert_eq!(asked(&sky), None, "its guns fire past it");
    sky.job.entries[1].memory.clear = ClearShot { way: v(1.0, 0.0, 0.0), left_m: 400.0, ..Default::default() };
    assert_eq!(asked(&sky), Some(0.0), "it waits");
}

#[test]
fn a_vain_search_waits_twice_as_long_each_time() {
    let mut sky = blocked(false, [400.0, 9000.0, 9000.0]);
    sky.fly(60.0);
    let tries = sky.shot(0).tries;
    assert!((3..=5).contains(&tries), "3 to 4.5 s, then 6, 12, 24: {tries}");
    assert!(length(sky.at(1)) < 1.0);
}

#[test]
fn turning_its_mains_onto_a_long_way_can_be_sooner() {
    let helm = ship(1, true).helm;
    let side = push(&helm, &Basis::IDENTITY, v(1.0, 0.0, 0.0));
    assert_eq!((side, push(&helm, &Basis::IDENTITY, v(0.0, 0.0, 1.0))), (1.0, 1.5));
    assert!((travel_s(100.0, 1.0, 1.0, 40.0) - 20.0).abs() < 1e-9);
    assert!((travel_s(4000.0, 1.0, 1.0, 40.0) - 140.0).abs() < 1e-9, "at its top speed most of the way");
    assert!(turn_s(&helm, 1.0) > 25.0);
}

// An Omega on its own helm: it takes over a minute to turn, so all it flies must be straight. Past the last station, 5 km broad, it
// goes out and round, and needs long to stop.
#[test]
fn a_hull_that_turns_slowly_gets_there_without_drifting_past() {
    let round = v(1000.0, 1000.0, 1000.0);
    for (half, x, most_s, most_m) in
        [(v(900.0, 9000.0, 900.0), 300.0, 170, 4700.0), (round, 300.0, 170, 4700.0), (v(2600.0, 9000.0, 900.0), 0.0, 290, 9000.0)]
    {
        let mut omega = ship(1, true);
        let slow = v(0.0018, 0.0018, 0.0018);
        omega.helm.cap =
            Capability { a_main: 1.2, a_retro: 0.6, a_rcs_x: 0.1, a_rcs_y: 0.1, rate_max: v(0.01745, 0.01745, 0.01396), alpha_max: slow };
        let half = [f64::from(half.x), f64::from(half.y), f64::from(half.z)];
        let mut sky = Sky::new(
            &[(1, v(0.0, 0.0, 100.0), OURS, SHIP), (2, v(0.0, 0.0, -4400.0), THEIRS, SHIP), (3, v(x, 200.0, -2200.0), OURS, half)],
            &[omega],
        );
        sky.helms = true;
        let (mut clear_s, mut widest) = (None, 0.0f32);
        for s in 0..420 {
            sky.fly(1.0);
            widest = widest.max(length(sub(sky.at(1), sky.at(2))));
            clear_s = if sky.between(3, 1, 2) { None } else { clear_s.or(Some(s)) };
        }
        assert!(clear_s.is_some_and(|s| s < most_s), "clear for good after {clear_s:?} s");
        assert!(widest < most_m, "no further off than it meant to go: {widest}");
        assert!(length(sky.rows.velocities[0]) < 10.0, "it lies there");
    }
}

#[test]
fn it_ends_its_move_though_the_friend_it_went_round_flies_off() {
    // It lies still beside a clear line; told against the friend, it would still be under way, and go after it.
    let mut sky = Sky::new(&[(1, ZERO, OURS, SHIP), (2, v(0.0, 0.0, -6000.0), THEIRS, SHIP), (3, v(900.0, 0.0, -700.0), OURS, SHIP)], &[ship(1, true)]);
    sky.fly(0.4);
    sky.rows.velocities[2] = v(40.0, 0.0, 0.0);
    sky.job.entries[0].memory.clear = ClearShot { way: v(1.0, 0.0, 0.0), left_m: 200.0, past: 3, ..Default::default() };
    sky.fly(0.4);
    assert_eq!(sky.shot(0).left_m, 0.0, "it is over");
    sky.fly(20.0);
    assert!(sky.at(1).z < -100.0 && sky.at(1).x.abs() < 20.0, "it closes in: {:?}", sky.at(1));
}

#[test]
fn come_round_a_station_it_wants_its_line_clear_with_room() {
    let half = [900.0, 9000.0, 900.0];
    for (past, moves) in [(0, false), (3, true)] {
        // The station's side stands 30 m off its middle's line.
        let mut sky = Sky::new(
            &[(1, v(0.0, 0.0, 100.0), OURS, SHIP), (2, v(0.0, 0.0, -2400.0), THEIRS, SHIP), (3, v(930.0, 0.0, -1200.0), OURS, half)],
            &[ship(1, true)],
        );
        sky.job.entries[0].memory.clear.past = past;
        sky.fly(90.0);
        assert_eq!(sky.at(1).x < -10.0, moves, "past {past}: {:?} {:?}", sky.at(1), sky.shot(0));
    }
}
