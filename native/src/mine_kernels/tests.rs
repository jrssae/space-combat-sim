// The mines' kernel (M10-T15), beside it and outside its engine-free guard (test builds only).
use std::collections::HashMap;
use std::sync::Arc;

use godot::builtin::Basis;

use super::*;
use crate::relations::{FRIENDLY, HOSTILE};
use crate::rows::{FLAG_DISABLED, ROLE_COMBAT, ROLE_SURFACE, Surface};
use crate::surface::from_packed;

const LIVE: u32 = FLAG_RIGID | FLAG_HULL_ACTIVE;
const FRIEND: u32 = 0;
const FOE: u32 = 1;
const N: usize = 2;

fn v(x: f32, y: f32, z: f32) -> Vector3 {
    Vector3::new(x, y, z)
}

fn specs() -> [Spec; KINDS] {
    let prox = Spec { trigger_m: 60.0, blast_m: 120.0, radar_m: 1000.0, ..Spec::NONE };
    let energy = Spec {
        trigger_m: 100.0,
        arm_s: 5.0,
        fuse_s: 10.0,
        blast_m: 300.0,
        clear_m: 450.0,
        toughness: 3,
        radar_m: 1000.0,
        ..Spec::NONE
    };
    let guided = Spec {
        trigger_m: 30.0,
        dormant_s: 60.0,
        speed_mps: 150.0,
        home_m: 800.0,
        turn_rad_s: 1.0,
        blast_m: 60.0,
        clear_m: 90.0,
        radar_m: 1000.0,
        ..Spec::NONE
    };
    [prox, energy, guided]
}

// The relations: side 0 and side 1 are enemies.
fn relations() -> Relations {
    Relations::new(N, &[FRIENDLY, HOSTILE, HOSTILE, FRIENDLY]).expect("two sides")
}

// One row per (body, faction, position, radius, flags); body 7 holds `surface` when one is given.
fn rows_of(bodies: &[(i64, u32, Vector3, f64, u32)], surface: Option<Surface>) -> Rows {
    let mut rows = Rows::default();
    for &(body, faction, at, radius, flags) in bodies {
        rows.body_ids.push(body);
        rows.ids.push(body);
        rows.faction_ix.push(faction);
        rows.positions.push(at);
        rows.velocities.push(Vector3::ZERO);
        rows.bases.push(Basis::IDENTITY);
        rows.angular.push(Vector3::ZERO);
        rows.radii.push(radius);
        rows.kinds.push(0);
        rows.flags.push(flags);
        rows.hull_ids.push(body + 1000);
        rows.handles.push(body);
        rows.rigid.push(flags & FLAG_RIGID != 0);
        rows.is_static.push(false);
        rows.is_mine.push(false);
        rows.hull_fraction.push(1.0);
        rows.target_ids.push(-1);
        rows.reach.push(0.0);
        rows.name_ids.push(0);
        rows.roles.push(if body == 7 && surface.is_some() { ROLE_SURFACE } else { ROLE_COMBAT });
    }
    rows.node_count = bodies.len();
    if let Some(s) = surface {
        let mut map = HashMap::new();
        map.insert(7_i64, Arc::new(s));
        rows.surfaces = Some(Arc::new(map));
    }
    rows
}

// A capital's box: half extents 20 x 10 x 200.
fn hull() -> Surface {
    let p = vec![0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 20.0, 10.0, 200.0];
    from_packed(&p, 0.0)
}

struct Sim {
    mines: Mines,
    rows: Rows,
    bolts: Bolts,
    out: StepOut,
    order: Vec<u32>,
    now_s: f64,
    tick: i64,
}

impl Sim {
    fn new(rows: Rows) -> Sim {
        let order = (0..rows.positions.len() as u32).collect();
        Sim { mines: Mines::default(), rows, bolts: Bolts::default(), out: StepOut::default(), order, now_s: 0.0, tick: 0 }
    }

    // A placed mine of `kind`, armed, at rest.
    fn place(&mut self, kind: u8, faction: u32, at: Vector3) -> usize {
        self.mines.lay(None, kind, faction, at, Vector3::ZERO, ARMED, 0.0, &specs()[kind as usize], 0).unwrap()
    }

    // One tick of a sixtieth of a second with the field's node at the World's origin.
    fn tick(&mut self) {
        self.tick_with(&specs());
    }

    // `tick`, the kinds' numbers being `specs`.
    fn tick_with(&mut self, specs: &[Spec; KINDS]) {
        let relations = relations();
        let w = World {
            rows: &self.rows,
            bolts: &self.bolts,
            hull_rows: &self.order,
            relations: &relations,
            origin: Vector3::ZERO,
            frame_velocity: Vector3::ZERO,
            tick: self.tick,
            now_s: self.now_s,
            delta: 1.0 / 60.0,
        };
        let row_of = |body: i64| self.rows.body_ids.iter().position(|&b| b == body).map_or(-1, |r| r as i64);
        clear_of_layers(&mut self.mines, specs, &self.rows, Vector3::ZERO, row_of);
        step(&mut self.mines, specs, &w, &mut self.out);
        self.tick += 1;
        self.now_s += 1.0 / 60.0;
    }

    // Ticks until a mine goes off or `n` ticks pass; the slots that went off.
    fn run(&mut self, n: usize) -> Vec<u32> {
        for _ in 0..n {
            self.tick();
            if !self.out.dets.is_empty() {
                return self.out.dets.iter().map(|d| d.0).collect();
            }
        }
        Vec::new()
    }
}

#[test]
fn a_hostile_inside_the_trigger_sets_a_mine_off_and_a_friend_does_not() {
    let mut s = Sim::new(rows_of(&[(1, FRIEND, v(0.0, 0.0, 70.0), 10.0, LIVE)], None));
    s.place(PROX, FRIEND, Vector3::ZERO);
    assert!(s.run(9).is_empty(), "a friend 60 m off its surface sets nothing off");
    s.rows.faction_ix[0] = FOE;
    // 70 m centre to centre less a 10 m sphere is exactly 60 m: inside.
    assert_eq!(s.run(9), vec![0], "a hostile within 60 m of its surface sets it off");
    assert_eq!(s.out.dets[0].1, CAUSE_TRIGGER);
}

#[test]
fn a_disguise_does_not_fool_a_mine() {
    let disguised = LIVE | ((FRIEND + 1) << crate::rows::FLAG_DISGUISE_SHIFT);
    let mut s = Sim::new(rows_of(&[(1, FOE, v(0.0, 0.0, 40.0), 5.0, disguised)], None));
    s.place(PROX, FRIEND, Vector3::ZERO);
    assert_eq!(s.run(3), vec![0], "a ship broadcasting the mine's own side is still an enemy by its true faction");
}

#[test]
fn the_trigger_is_measured_from_a_big_hulls_surface_not_its_sphere() {
    // The hull's sphere is 400 m: by the sphere a mine 300 m off its middle would be inside; by the box it is 280 m off.
    let mut s = Sim::new(rows_of(&[(7, FOE, Vector3::ZERO, 400.0, LIVE)], Some(hull())));
    s.place(PROX, FRIEND, v(300.0, 0.0, 0.0));
    assert!(s.run(9).is_empty());
    s.mines.local[0] = v(70.0, 0.0, 0.0);
    s.mines.dirty = true;
    assert_eq!(s.run(9), vec![0], "70 m off the middle is 50 m off the box: inside the 60 m trigger");
}

#[test]
fn a_touch_sets_off_a_mine_of_any_side_on_any_tick_also_for_a_fast_hull() {
    let mut s = Sim::new(rows_of(&[(1, FRIEND, v(0.0, 0.0, 0.0), 2.0, LIVE)], None));
    s.place(PROX, FRIEND, v(0.0, 0.0, 0.0));
    s.tick();
    assert_eq!(s.out.dets, vec![(0, CAUSE_TOUCH)], "its own side's hull touching the body sets it off, off the cadence");
    // A fast hull between ticks: 3 000 m/s is 50 m a tick, from 30 m before the mine to 20 m past it.
    let mut s = Sim::new(rows_of(&[(1, FOE, v(0.0, 0.0, 20.0), 2.0, LIVE)], None));
    s.rows.velocities[0] = v(0.0, 0.0, 3000.0);
    s.place(PROX, FOE, Vector3::ZERO);
    s.tick();
    assert_eq!(s.out.dets, vec![(0, CAUSE_TOUCH)]);
}

#[test]
fn a_laid_mine_arms_late_and_ignores_its_own_ships_touch_for_a_while() {
    let mut s = Sim::new(rows_of(&[(5, FRIEND, v(0.0, 0.0, 0.0), 2.0, LIVE), (6, FOE, v(0.0, 0.0, 40.0), 5.0, LIVE)], None));
    let spec = Spec { arm_s: 2.0, ..specs()[PROX as usize] };
    s.mines.lay(None, PROX, FRIEND, Vector3::ZERO, Vector3::ZERO, DORMANT, 0.0, &spec, 5).unwrap();
    for _ in 0..60 {
        s.tick();
        assert!(s.out.dets.is_empty(), "unarmed for 2 s, and its own ship's touch is ignored for {OWN_GRACE_S} s");
    }
    for _ in 0..70 {
        s.tick();
    }
    assert_eq!(s.out.dets.iter().map(|d| d.0).collect::<Vec<_>>(), vec![0], "armed at 2 s the hostile 40 m off sets it off");
}

// A mine of `FRIEND`'s homing along a line, its bolt row the core's.
fn flying(s: &mut Sim, from: Vector3, way: Vector3) -> usize {
    let spec = specs()[GUIDED as usize];
    let slot = s.mines.lay(None, GUIDED, FRIEND, from, Vector3::ZERO, FLYING, 0.0, &spec, 0).unwrap();
    s.bolts.insert_owned(-1, from, scale(way, 150.0), FRIEND, 0, 3, 1.0, 0.0, [1.0; 4], 255, 60.0, 0);
    s.mines.bolt[slot] = -1;
    slot
}

#[test]
fn a_dropped_energy_mine_drifts_astern_arms_and_goes_off_on_any_hostile_near_it() {
    // Its ship flies on ahead at 100 m/s; the mine leaves 20 m/s slower.
    let mut s = Sim::new(rows_of(&[(LAYER, FRIEND, v(0.0, 0.0, -20.0), 10.0, LIVE), (1, FOE, v(9000.0, 0.0, 0.0), 8.0, LIVE)], None));
    let spec = specs()[ENERGY as usize];
    let slot = s.mines.lay(None, ENERGY, FRIEND, Vector3::ZERO, v(0.0, 0.0, -80.0), DORMANT, 0.0, &spec, LAYER).unwrap();
    let mut armed_s = 0.0;
    for _ in 0..40 * 60 {
        s.rows.positions[0].z -= 100.0 / 60.0;
        s.tick();
        assert_ne!(s.mines.state[slot], FLYING, "never under its own power");
        if s.mines.state[slot] == ARMED {
            armed_s = s.now_s;
            break;
        }
    }
    assert!((21.0..23.0).contains(&armed_s), "live once its ship is one and a half blasts away: {armed_s} s");
    assert!((f64::from(s.mines.local[slot].z) + 80.0 * armed_s).abs() < 2.0, "it drifts on: {:?}", s.mines.local[slot]);
    assert!(s.out.launches.is_empty() && s.out.dets.is_empty());
    s.rows.positions[1] = add(s.mines.local[slot], v(100.0, 0.0, 0.0));
    assert_eq!(s.run(6), vec![slot as u32], "a fighter 90 m off");
    assert_eq!(s.out.dets[0].1, CAUSE_TRIGGER);
}

#[test]
fn a_laid_energy_mines_fuse_runs_from_when_it_arms_and_a_placed_one_has_none() {
    let mut s = layer_at(5000.0);
    let slot = laid(&mut s, ENERGY, DORMANT);
    assert_eq!(s.run(60 * 20), vec![slot as u32]);
    assert_eq!(s.out.dets[0].1, CAUSE_FUSE);
    assert!((s.now_s - 15.0).abs() < 0.1, "5 s to arm and 10 of fuse: {} s", s.now_s);
    let mut s = layer_at(5000.0);
    s.place(ENERGY, FRIEND, Vector3::ZERO);
    assert!(s.run(60 * 20).is_empty());
}

#[test]
fn a_shot_down_mine_is_out_of_play_without_a_blast_and_a_missing_row_goes_off() {
    let mut s = Sim::new(rows_of(&[(1, FRIEND, v(0.0, 0.0, 9000.0), 8.0, LIVE)], None));
    let slot = flying(&mut s, v(0.0, 0.0, -3000.0), v(0.0, 0.0, 1.0));
    s.bolts.spent[0] = true;
    s.tick();
    assert_eq!(s.out.downed, vec![slot as u32]);
    assert!(s.out.dets.is_empty());
    let mut s = Sim::new(rows_of(&[(1, FRIEND, v(0.0, 0.0, 9000.0), 8.0, LIVE)], None));
    let slot = flying(&mut s, v(0.0, 0.0, -3000.0), v(0.0, 0.0, 1.0));
    s.bolts.retain_owned(&[false]);
    s.tick();
    assert_eq!(s.out.dets, vec![(slot as u32, CAUSE_FLIGHT)], "a row that struck something is gone: the mine goes off");
}

#[test]
fn a_guided_mine_sleeps_wakes_homes_and_goes_off_within_its_trigger() {
    let mut s = Sim::new(rows_of(&[(1, FOE, v(0.0, 0.0, -500.0), 6.0, LIVE)], None));
    let slot = s.mines.lay(None, GUIDED, FRIEND, Vector3::ZERO, Vector3::ZERO, DORMANT, 0.0, &specs()[GUIDED as usize], 0).unwrap();
    for _ in 0..(60 * 59) {
        s.tick();
        assert_eq!(s.mines.state[slot], DORMANT, "dormant for 60 s");
    }
    for _ in 0..180 {
        s.tick();
        if s.mines.state[slot] == FLYING {
            break;
        }
    }
    assert_eq!(s.mines.state[slot], FLYING, "awake, it takes off toward the hostile 500 m off");
    assert_eq!(s.out.launches.len(), 1);
    let (_, _, vel) = s.out.launches[0];
    assert!((f64::from(length(vel)) - 150.0).abs() < 1e-3 && vel.z < 0.0);
}

#[test]
fn a_homing_mine_with_nothing_left_to_chase_stops_and_waits() {
    let mut s = Sim::new(rows_of(&[(1, FOE, v(0.0, 0.0, -500.0), 6.0, LIVE)], None));
    let slot = s.mines.lay(None, GUIDED, FRIEND, Vector3::ZERO, Vector3::ZERO, ARMED, 0.0, &specs()[GUIDED as usize], 0).unwrap();
    s.mines.state[slot] = FLYING;
    s.mines.fixed[slot] = false;
    s.bolts.insert_owned(-1, Vector3::ZERO, v(0.0, 0.0, -150.0), FRIEND, 0, 3, 1.0, 0.0, [1.0; 4], 255, 60.0, 0);
    s.mines.bolt[slot] = -1;
    s.rows.positions[0] = v(0.0, 0.0, -5000.0);
    s.tick();
    assert_eq!(s.out.spends, vec![-1]);
    assert_eq!((s.mines.state[slot], s.mines.fixed[slot]), (ARMED, true));
    // And in range again it is steered, and inside 30 m of the hull it goes off.
    s.rows.positions[0] = v(0.0, 0.0, -500.0);
    s.mines.state[slot] = FLYING;
    s.mines.fixed[slot] = false;
    s.mines.bolt[slot] = -1;
    s.tick();
    assert_eq!(s.out.steers.len(), 1);
    s.bolts.positions[0] = v(0.0, 0.0, -470.0);
    s.tick();
    assert_eq!(s.out.dets, vec![(slot as u32, CAUSE_TRIGGER)]);
}

#[test]
fn a_blast_reaches_the_mines_whose_body_it_touches() {
    let mut s = Sim::new(rows_of(&[], None));
    let (a, b, c) = (s.place(PROX, FRIEND, v(0.0, 0.0, 0.0)), s.place(PROX, FRIEND, v(100.0, 0.0, 0.0)), s.place(PROX, FRIEND, v(125.0, 0.0, 0.0)));
    s.mines.rebuild_grid();
    let mut out = Vec::new();
    in_blast(&s.mines, &specs(), Vector3::ZERO, Vector3::ZERO, 120.0, &mut out);
    assert_eq!(out, vec![a as u32, b as u32], "123 m (radius and body) reaches 100 m but not 125 m: {c}");
    s.mines.retire(b);
    out.clear();
    in_blast(&s.mines, &specs(), Vector3::ZERO, Vector3::ZERO, 120.0, &mut out);
    assert_eq!(out, vec![a as u32], "a spent mine is not reached");
}

#[test]
fn the_radar_shows_a_hostile_mine_only_close_and_its_own_always() {
    let mut s = Sim::new(rows_of(&[], None));
    let (own, far, near) = (s.place(PROX, FRIEND, v(0.0, 0.0, 3000.0)), s.place(PROX, FOE, v(0.0, 0.0, 1500.0)), s.place(PROX, FOE, v(0.0, 0.0, 900.0)));
    let relations = relations();
    let w = World {
        rows: &s.rows,
        bolts: &s.bolts,
        hull_rows: &s.order,
        relations: &relations,
        origin: Vector3::ZERO,
        frame_velocity: Vector3::ZERO,
        tick: 0,
        now_s: 0.0,
        delta: 0.0,
    };
    let mut out = Vec::new();
    radar(&s.mines, &specs(), &w, Vector3::ZERO, FRIEND, 4000.0, &mut out);
    assert_eq!(out, vec![own as u32, near as u32], "an own mine 3 km off shows, an enemy's 1.5 km off does not ({far})");
}

#[test]
fn the_same_ticks_give_the_same_mines() {
    let build = || {
        let mut s = Sim::new(rows_of(&[(1, FOE, v(0.0, 0.0, 55.0), 6.0, LIVE), (2, FOE, v(300.0, 0.0, 0.0), 6.0, LIVE)], None));
        for k in 0..20 {
            s.place(PROX, FRIEND, v(k as f32 * 15.0, 0.0, 0.0));
        }
        let mut dets = Vec::new();
        for _ in 0..30 {
            s.tick();
            dets.extend(s.out.dets.iter().copied());
        }
        dets
    };
    assert_eq!(build(), build());
}

#[test]
fn a_mine_turns_no_faster_than_its_turn_rate() {
    let from = v(1.0, 0.0, 0.0);
    let to = v(0.0, 1.0, 0.0);
    let t = turn_toward(from, to, 0.1);
    assert!((f64::from(dot(t, from)).acos() - 0.1).abs() < 1e-4, "{t:?}");
    assert_eq!(turn_toward(from, to, 2.0), to, "within reach it points straight at it");
}

// A shot (an owned bolt of `kind` and side `faction`) lying `off` from the flying mine's row, not moving.
fn shot_beside_mine(s: &mut Sim, faction: u32, kind: u8, off: Vector3) -> usize {
    let at = add(s.bolts.positions[0], off);
    let p = s.bolts.insert_owned(-2 - s.bolts.owned as i64, at, Vector3::ZERO, faction, 0, kind, 0.25, 10.0, [1.0; 4], 255, 60.0, 0);
    s.bolts.last_steps[p] = Vector3::ZERO;
    p
}

#[test]
fn a_hostile_shot_that_meets_a_mine_in_flight_takes_one_of_its_hits_and_a_friendly_or_a_beam_does_not() {
    let mut s = Sim::new(rows_of(&[(1, FOE, v(0.0, 0.0, -2300.0), 8.0, LIVE)], None)); // what it homes on
    let slot = flying(&mut s, v(0.0, 0.0, -3000.0), v(0.0, 0.0, 1.0));
    s.bolts.set_hits_left(0, 3);
    s.bolts.last_steps[0] = scale(s.bolts.velocities[0], 1.0 / 60.0);
    shot_beside_mine(&mut s, FRIEND, 7, v(1.0, 0.0, 0.0));
    shot_beside_mine(&mut s, FOE, 8, v(1.0, 0.0, 0.0));
    shot_beside_mine(&mut s, FOE, 7, v(40.0, 0.0, 0.0));
    s.tick();
    assert!(s.out.shot_hits.is_empty(), "the mine's own side's bolt, a beam and a bolt 40 m off meet nothing");
    let hit = shot_beside_mine(&mut s, FOE, 7, v(1.0, 0.0, 0.0));
    s.tick();
    assert_eq!(s.out.shot_hits, vec![(hit as u32, slot as u32, 2)], "a hostile bolt takes one of three hits");
    assert!(s.out.downed.is_empty());
}

#[test]
fn three_hostile_shots_shoot_down_a_mine_with_three_hits_and_a_fourth_finds_nothing() {
    let mut s = Sim::new(rows_of(&[(1, FRIEND, v(0.0, 0.0, 9000.0), 8.0, LIVE)], None));
    let slot = flying(&mut s, v(0.0, 0.0, -3000.0), v(0.0, 0.0, 1.0));
    s.bolts.set_hits_left(0, 3);
    s.bolts.last_steps[0] = scale(s.bolts.velocities[0], 1.0 / 60.0);
    let shots: Vec<usize> = (0..4).map(|_| shot_beside_mine(&mut s, FOE, 7, v(1.0, 0.0, 0.0))).collect();
    s.tick();
    let lefts: Vec<u8> = s.out.shot_hits.iter().map(|h| h.2).collect();
    assert_eq!(lefts, vec![2, 1, 0], "the first three bolts, in row order, take its three hits");
    assert!(s.out.shot_hits.iter().all(|h| h.1 == slot as u32 && h.0 != shots[3] as u32), "the fourth is not used");
}

#[test]
fn a_mine_laid_in_a_spent_slot_hits_as_its_kind_does() {
    let mut s = Sim::new(rows_of(&[], None));
    let slot = s.mines.lay(None, GUIDED, FRIEND, Vector3::ZERO, Vector3::ZERO, DORMANT, 0.0, &specs()[GUIDED as usize], 5).unwrap();
    assert_eq!(s.mines.blast_scale[slot], 1.0);
    s.mines.blast_scale[slot] = 1.8;
    assert!(s.mines.retire(slot));
    let again = s.mines.lay(Some(slot), GUIDED, FRIEND, Vector3::ZERO, Vector3::ZERO, DORMANT, 1.0, &specs()[GUIDED as usize], 6).unwrap();
    assert_eq!(s.mines.blast_scale[again], 1.0, "a harder mine's scale does not stay with its slot");
}

/// The ship that lays, in these tests.
const LAYER: i64 = 5;

// A mine of `kind` ship `LAYER` laid at the origin, at rest, in `state`.
fn laid(s: &mut Sim, kind: u8, state: u8) -> usize {
    s.mines.lay(None, kind, FRIEND, Vector3::ZERO, Vector3::ZERO, state, s.now_s, &specs()[kind as usize], LAYER).unwrap()
}

// The laying ship (10 m of radius) with its hull `gap` m from the origin, and a hostile fighter far off as row 1.
fn layer_at(gap: f32) -> Sim {
    Sim::new(rows_of(&[(LAYER, FRIEND, v(0.0, 0.0, gap + 10.0), 10.0, LIVE), (1, FOE, v(9000.0, 0.0, 0.0), 6.0, LIVE)], None))
}

fn seconds(s: &mut Sim, n: usize) {
    for _ in 0..n * 60 {
        s.tick();
    }
}

#[test]
fn a_laid_mine_is_live_only_when_its_time_is_over_and_its_ship_has_been_clear_of_it() {
    // Its time over, its ship 89 m off: it waits, and goes live the tick the hull is 90 m away.
    let mut s = layer_at(89.0);
    let slot = laid(&mut s, GUIDED, DORMANT);
    seconds(&mut s, 70);
    assert_eq!((s.mines.state[slot], s.mines.standing(LAYER)), (DORMANT, (0, 1, 0)));
    s.rows.positions[0] = v(0.0, 0.0, 100.1);
    s.tick();
    assert_eq!((s.mines.state[slot], s.mines.standing(LAYER)), (ARMED, (1, 0, 0)));
    // Once live it stays live, whatever its ship does.
    s.rows.positions[0] = v(0.0, 0.0, 40.0);
    seconds(&mut s, 2);
    assert_eq!(s.mines.standing(LAYER), (1, 0, 0));
    // Clear at once, it still waits out its time, though its ship comes back meanwhile.
    let mut s = layer_at(91.0);
    let slot = laid(&mut s, GUIDED, DORMANT);
    s.tick();
    s.rows.positions[0] = v(0.0, 0.0, 40.0);
    seconds(&mut s, 59);
    assert_eq!(s.mines.state[slot], DORMANT);
    seconds(&mut s, 2);
    assert_eq!(s.mines.state[slot], ARMED);
}

#[test]
fn a_hostile_beside_a_mine_that_is_not_live_yet_sets_nothing_off_but_a_touch_does() {
    let mut s = layer_at(50.0);
    let slot = laid(&mut s, GUIDED, DORMANT);
    s.rows.positions[1] = v(25.0, 0.0, 0.0);
    seconds(&mut s, 70);
    assert!(s.out.dets.is_empty() && s.out.launches.is_empty(), "19 m off its surface, the ship that laid it 50 m off");
    s.rows.positions[1] = v(8.0, 0.0, 0.0);
    s.tick();
    assert_eq!(s.out.dets, vec![(slot as u32, CAUSE_TOUCH)]);
}

#[test]
fn a_layer_destroyed_or_gone_holds_nothing_back_but_the_time_still_counts() {
    for how in ["destroyed", "hulk", "gone"] {
        let mut s = layer_at(20.0);
        let slot = laid(&mut s, GUIDED, DORMANT);
        seconds(&mut s, 5);
        assert!(!s.mines.clear[slot]);
        match how {
            "destroyed" => s.rows.flags[0] = FLAG_RIGID,
            "hulk" => s.rows.flags[0] = LIVE | FLAG_HULK,
            _ => s.rows.body_ids[0] = 77,
        }
        seconds(&mut s, 54);
        assert_eq!((s.mines.clear[slot], s.mines.state[slot]), (true, DORMANT), "{how}");
        seconds(&mut s, 2);
        assert_eq!(s.mines.state[slot], ARMED, "{how}");
    }
    // One without power still has its crew.
    let mut s = layer_at(20.0);
    let slot = laid(&mut s, GUIDED, DORMANT);
    s.rows.flags[0] = LIVE | FLAG_DISABLED;
    seconds(&mut s, 70);
    assert_eq!(s.mines.state[slot], DORMANT);
}

#[test]
fn a_placed_mine_has_no_ship_to_wait_for_and_takes_no_order() {
    let mut s = Sim::new(rows_of(&[(1, FOE, v(0.0, 0.0, 55.0), 6.0, LIVE)], None));
    let slot = s.place(PROX, FRIEND, Vector3::ZERO);
    s.mines.make_safe(0, true);
    assert!(s.mines.is_live(slot) && s.mines.clear[slot] && !s.mines.safe[slot]);
    assert_eq!(s.run(3), vec![slot as u32]);
}

#[test]
fn an_energy_mine_beside_its_own_ship_waits_there_and_its_fuse_with_it() {
    let mut s = layer_at(400.0);
    let slot = laid(&mut s, ENERGY, DORMANT);
    seconds(&mut s, 20);
    assert_eq!((s.mines.state[slot], s.out.dets.len()), (DORMANT, 0));
    s.rows.positions[0] = v(0.0, 0.0, 500.0);
    s.tick();
    assert_eq!(s.mines.state[slot], ARMED);
    let from = s.now_s;
    assert_eq!(s.run(60 * 11), vec![slot as u32]);
    assert!((s.now_s - from - 10.0).abs() < 0.1, "{} s", s.now_s - from);
}

#[test]
fn a_safe_mine_neither_triggers_nor_homes_nor_burns_its_fuse_until_it_is_made_live() {
    // Homing at a hostile 500 m off, a guided mine made safe stops where it is.
    let mut s = Sim::new(rows_of(&[(1, FOE, v(0.0, 0.0, -500.0), 6.0, LIVE)], None));
    let guided = laid(&mut s, GUIDED, ARMED);
    s.tick();
    while s.out.launches.is_empty() {
        s.tick();
    }
    s.bolts.insert_owned(-1, Vector3::ZERO, v(0.0, 0.0, -150.0), FRIEND, LAYER, 3, 1.0, 0.0, [1.0; 4], 255, 60.0, 0);
    s.mines.bolt[guided] = -1;
    s.mines.make_safe(LAYER, true);
    s.tick();
    assert_eq!((s.out.spends.clone(), s.mines.vel[guided], s.mines.standing(LAYER)), (vec![-1], Vector3::ZERO, (0, 0, 1)));
    s.bolts.retain_owned(&[false]);
    // A hostile inside its trigger does nothing, and one laid later is safe too.
    s.rows.positions[0] = v(0.0, 0.0, -30.0);
    let later = laid(&mut s, GUIDED, DORMANT);
    s.mines.local[later] = v(2000.0, 0.0, 0.0);
    seconds(&mut s, 70);
    assert!(s.out.dets.is_empty() && s.out.launches.is_empty());
    assert_eq!(s.mines.standing(LAYER), (0, 0, 2));
    // Live again it does its work.
    s.mines.make_safe(LAYER, false);
    assert_eq!(s.mines.standing(LAYER), (2, 0, 0));
    for _ in 0..3 {
        s.tick();
    }
    assert_eq!(s.mines.state[guided], FLYING);
    // An energy mine's fuse stands still, and burns its whole length afterwards.
    let mut s = layer_at(5000.0);
    let energy = laid(&mut s, ENERGY, DORMANT);
    seconds(&mut s, 6);
    s.mines.make_safe(LAYER, true);
    seconds(&mut s, 30);
    assert!(s.out.dets.is_empty());
    s.mines.make_safe(LAYER, false);
    seconds(&mut s, 9);
    assert!(s.out.dets.is_empty());
    assert_eq!(s.run(90), vec![energy as u32]);
    assert_eq!(s.out.dets[0].1, CAUSE_FUSE);
}

#[test]
fn a_safe_mine_still_goes_off_when_touched_or_reached_by_a_blast_and_only_its_own_ships_are_safe() {
    let mut s = layer_at(300.0);
    let slot = laid(&mut s, GUIDED, ARMED);
    let other = s.mines.lay(None, GUIDED, FRIEND, v(0.0, 500.0, 0.0), Vector3::ZERO, ARMED, 0.0, &specs()[GUIDED as usize], 6).unwrap();
    s.mines.make_safe(LAYER, true);
    assert_eq!((s.mines.safe[slot], s.mines.safe[other]), (true, false));
    s.tick();
    let mut out = Vec::new();
    in_blast(&s.mines, &specs(), Vector3::ZERO, v(0.0, 0.0, 50.0), 60.0, &mut out);
    assert_eq!(out, vec![slot as u32]);
    s.rows.positions[1] = v(8.0, 0.0, 0.0);
    s.tick();
    assert_eq!(s.out.dets, vec![(slot as u32, CAUSE_TOUCH)]);
}

#[test]
fn a_ship_that_forgets_its_order_lays_live_mines_and_leaves_the_others_as_they_are() {
    let mut s = layer_at(300.0);
    laid(&mut s, GUIDED, DORMANT);
    s.mines.make_safe(LAYER, true);
    s.mines.forget_safe(LAYER);
    let slot = laid(&mut s, GUIDED, DORMANT);
    assert!(!s.mines.lays_safe(LAYER));
    assert_eq!(s.mines.standing(LAYER), (0, 1, 1));
    // The slot of a safe mine holds a live one next.
    s.mines.make_safe(LAYER, true);
    s.mines.retire(slot);
    s.mines.forget_safe(LAYER);
    assert_eq!(laid(&mut s, GUIDED, DORMANT), slot);
    assert!(!s.mines.safe[slot]);
}

#[test]
fn a_laid_guided_mines_time_runs_out_without_a_blast_unless_a_hostile_comes_first() {
    let spec = Spec { dormant_s: 1.0, fuse_s: 10.0, ..specs()[GUIDED as usize] };
    let run = |hostile_at: Option<f64>| {
        let mut s = layer_at(5000.0);
        let slot = s.mines.lay(None, GUIDED, FRIEND, Vector3::ZERO, Vector3::ZERO, DORMANT, 0.0, &spec, LAYER).unwrap();
        for _ in 0..60 * 20 {
            if hostile_at.is_some_and(|at| s.now_s >= at) {
                s.rows.faction_ix[0] = FOE;
                s.rows.positions[0] = v(0.0, 0.0, 500.0);
            }
            s.tick_with(&[spec; KINDS]);
            if !(s.out.faded.is_empty() && s.out.launches.is_empty() && s.out.dets.is_empty()) {
                break;
            }
        }
        (slot as u32, s)
    };
    let (slot, s) = run(None);
    assert_eq!((s.out.faded.clone(), s.out.dets.len()), (vec![slot], 0));
    assert!((s.now_s - 11.0).abs() < 0.1, "1 s asleep and 10 of life: {} s", s.now_s);
    let (slot, s) = run(Some(8.0));
    assert_eq!((s.out.launches[0].0, s.out.faded.len()), (slot, 0), "it still homes on what comes near in time");
}

#[test]
fn a_full_field_gives_up_its_oldest_mine_that_nobody_is_near() {
    let mut s = Sim::new(rows_of(&[(1, FRIEND, v(0.0, 0.0, 500.0), 10.0, LIVE)], None));
    s.mines.limit = Some(4);
    for (k, at) in [(3.0, 9000.0), (1.0, 0.0), (2.0, 5000.0), (2.0, 7000.0)] {
        assert!(!s.mines.is_full());
        s.mines.lay(None, ENERGY, FRIEND, v(0.0, 0.0, at), Vector3::ZERO, DORMANT, k, &specs()[ENERGY as usize], LAYER).unwrap();
    }
    assert!(s.mines.is_full());
    let oldest = |s: &Sim, spared: &[usize]| oldest_alone(&s.mines, &specs(), &s.rows, &s.order, Vector3::ZERO, |i| spared.contains(&i));
    assert_eq!(oldest(&s, &[]), Some(2), "the oldest has a ship 490 m off; the next two are of an age, so the lower slot");
    assert_eq!(oldest(&s, &[2, 3]), Some(0));
    assert_eq!(oldest(&s, &[0, 2, 3]), None, "one with company stays");
}

#[test]
fn a_mine_facing_straight_away_from_its_target_turns_at_its_rate() {
    for from in [v(0.0, 0.0, 1.0), v(1.0, 0.0, 0.0), normalized(v(0.3, -0.8, 0.5))] {
        let mut now = from;
        for step in 1..=10 {
            now = turn_toward(now, scale(from, -1.0), 0.1);
            let turned = libm::acos(f64::from(dot(from, now)).clamp(-1.0, 1.0));
            assert!((turned - 0.1 * f64::from(step)).abs() < 1e-3, "{from:?}, step {step}: {turned} rad");
            assert!((length(now) - 1.0).abs() < 1e-5);
        }
    }
}

// Where `kind`'s picture shows `slot` a `fraction` of a tick on, or none when it is hidden there.
fn shown_at(s: &mut Sim, kind: u8, slot: usize, fraction: f64) -> Option<Vector3> {
    let mut out = Vec::new();
    s.mines.redraw[kind as usize] = true;
    assert!(s.mines.picture(kind, 1.0 / 60.0, fraction, &mut out));
    let row = &out[slot * DRAW_LEN..(slot + 1) * DRAW_LEN];
    (row[0] == 1.0).then(|| v(row[3], row[7], row[11]))
}

#[test]
fn a_drifting_mines_picture_is_where_the_mine_is_between_two_ticks_too() {
    let mut s = Sim::new(rows_of(&[], None));
    let speed = v(200.0, 0.0, -30.0);
    for kind in [PROX, ENERGY, GUIDED] {
        s.mines.lay(None, kind, FRIEND, v(0.0, 50.0, 0.0), speed, ARMED, 0.0, &specs()[kind as usize], 0).unwrap();
    }
    for _ in 0..3600 {
        s.tick();
    }
    for (slot, kind) in [PROX, ENERGY, GUIDED].into_iter().enumerate() {
        let at = s.mines.local[slot];
        assert!(length(sub(at, v(12000.0, 50.0, -1800.0))) < 5.0, "a minute on: {at:?}");
        assert_eq!(shown_at(&mut s, kind, slot, 1.0), Some(at));
        let halfway = shown_at(&mut s, kind, slot, 0.5).unwrap();
        assert!(length(sub(halfway, sub(at, scale(speed, 0.5 / 60.0)))) < 1e-2, "{halfway:?}");
        assert_eq!(shown_at(&mut s, (kind + 1) % 3, slot, 1.0), None, "only in its own kind's picture");
    }
}

#[test]
fn a_picture_is_filled_again_only_while_a_mine_of_its_kind_moves_or_after_a_change() {
    let mut s = Sim::new(rows_of(&[], None));
    let mut out = Vec::new();
    let mut fresh = |s: &mut Sim| [PROX, ENERGY, GUIDED].map(|k| s.mines.picture(k, 1.0 / 60.0, 0.5, &mut out));
    s.mines.reserve_slots(4);
    let still = s.place(PROX, FRIEND, Vector3::ZERO);
    assert_eq!(fresh(&mut s), [true, false, false]);
    s.tick();
    assert_eq!(fresh(&mut s), [false; 3], "one at rest keeps its picture");
    let drifts = s.mines.lay(None, ENERGY, FRIEND, Vector3::ZERO, v(1.0, 0.0, 0.0), DORMANT, 0.0, &specs()[ENERGY as usize], 0).unwrap();
    for _ in 0..3 {
        s.tick();
        assert_eq!(fresh(&mut s), [false, true, false]);
    }
    s.mines.retire(drifts);
    s.mines.retire(still);
    assert_eq!(fresh(&mut s), [true, true, false], "once more, to hide what is gone");
    assert_eq!(fresh(&mut s), [false; 3]);
}

#[test]
fn a_mine_in_flight_is_drawn_on_from_its_place_and_named_when_it_stops() {
    let mut s = Sim::new(rows_of(&[], None));
    let slot = s.mines.lay(None, GUIDED, FRIEND, Vector3::ZERO, v(150.0, 0.0, 0.0), FLYING, 0.0, &specs()[GUIDED as usize], 0).unwrap();
    // The bolts take the tick's step after the mines' turn.
    let on = shown_at(&mut s, GUIDED, slot, 0.5).unwrap();
    assert!((on.x - 1.25).abs() < 1e-4, "{on:?}");
    s.bolts.insert_owned(-1, Vector3::ZERO, v(150.0, 0.0, 0.0), FRIEND, 0, 3, 1.0, 0.0, [1.0; 4], 255, 60.0, 0);
    s.mines.bolt[slot] = -1;
    s.tick(); // nothing left to chase
    assert_eq!((s.out.stopped.clone(), s.mines.fixed[slot], s.mines.redraw[GUIDED as usize]), (vec![slot as u32], true, true));
}
