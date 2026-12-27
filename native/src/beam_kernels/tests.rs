// The capital beams (M10-T12), beside the kernel and outside its engine-free guard (test builds only).
use std::collections::HashMap;
use std::sync::Arc;

use godot::builtin::Basis;

use super::*;
use crate::relations::{FRIENDLY, HOSTILE};
use crate::rows::{FLAG_DISABLED, FLAG_DISGUISE_SHIFT, FLAG_HULL_ACTIVE, FLAG_RIGID, FLAG_TIER, FarPart, ROLE_COMBAT, ROLE_SURFACE, Surface};
use crate::surface::from_packed;

mod bay_lane;
mod civilians;
mod holding;
mod stations;
mod stealth;
mod turns;

const LIVE: u32 = FLAG_RIGID | FLAG_HULL_ACTIVE;
const DT: f64 = 1.0 / 60.0;

fn v(x: f32, y: f32, z: f32) -> Vector3 {
    Vector3::new(x, y, z)
}

// One row per (body, position, radius, kind, faction, flags); body 7 holds `surface` when one is given.
fn rows_of(bodies: &[(i64, Vector3, f64, u8, u32, u32)], surface: Option<Surface>) -> Rows {
    let mut rows = Rows::default();
    for &(body, at, radius, kind, faction, flags) in bodies {
        rows.body_ids.push(body);
        rows.ids.push(body + 5000); // the target marker's id
        rows.faction_ix.push(faction);
        rows.positions.push(at);
        rows.velocities.push(Vector3::ZERO);
        rows.bases.push(Basis::IDENTITY);
        rows.angular.push(Vector3::ZERO);
        rows.radii.push(radius);
        rows.kinds.push(kind);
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
        rows.roles.push(if body == 7 && surface.is_some() {
            ROLE_SURFACE
        } else {
            ROLE_COMBAT
        });
    }
    rows.node_count = bodies.len();
    if let Some(s) = surface {
        let mut map = HashMap::new();
        map.insert(7_i64, Arc::new(s));
        rows.surfaces = Some(Arc::new(map));
    }
    rows
}

// A long box along z (half extents 20 x 10 x 200) and a capsule above it, the second volume.
fn hull() -> Surface {
    let mut p = vec![
        0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 20.0, 10.0, 200.0,
    ];
    p.extend([
        1.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 40.0, 150.0, 5.0, 8.0, 0.0,
    ]);
    from_packed(&p, 0.0)
}

fn pulsed() -> BeamSpec {
    BeamSpec {
        kind: PULSED,
        damage: 100.0,
        dps: 0.0,
        on_s: 0.0,
        cycle_s: 8.0,
        charge_s: 0.5,
        range_m: 8000.0,
        turn_rad_s: 4f64.to_radians(),
    }
}

fn sustained() -> BeamSpec {
    BeamSpec {
        kind: SUSTAINED,
        damage: 0.0,
        dps: 40.0,
        on_s: 3.0,
        cycle_s: 12.0,
        charge_s: 1.0,
        range_m: 7000.0,
        turn_rad_s: 3f64.to_radians(),
    }
}

// Factions 0 and 1 hostile to each other, 2 friendly to everyone.
fn table() -> Relations {
    Relations::new(3, &[FRIENDLY, HOSTILE, FRIENDLY, HOSTILE, FRIENDLY, FRIENDLY, FRIENDLY, FRIENDLY, FRIENDLY]).expect("three factions")
}

struct Run {
    rows: Rows,
    beams: Vec<Beam>,
    owners: Vec<Owner>,
    owner_of: Vec<u32>,
    relations: Relations,
    lane: FriendLane,
}

impl Run {
    // A shooter at the origin (body 1, faction 0, a capital) with one emitter looking along -z, 45 deg each way.
    fn new(rows: Rows, spec: BeamSpec) -> Run {
        let mut beam = Beam::new(
            1,
            v(0.0, 0.0, -10.0),
            v(0.0, 0.0, -1.0),
            45f64.to_radians(),
            spec,
        );
        beam.pick_wait = 0;
        Run {
            rows,
            beams: vec![beam],
            owners: vec![Owner {
                body: 1,
                bodies: vec![1],
                ..Owner::default()
            }],
            owner_of: vec![0],
            relations: table(),
            lane: FriendLane::default(),
        }
    }

    // `ticks` steps; every hit and line, in order.
    fn steps(&mut self, ticks: usize) -> (Vec<BeamHit>, Vec<BeamDraw>) {
        let order: Vec<u32> = (0..self.rows.positions.len() as u32).collect();
        let owner_rows: Vec<i32> = self
            .owners
            .iter()
            .map(|o| {
                self.rows
                    .body_ids
                    .iter()
                    .position(|&b| b == o.body)
                    .map_or(-1, |r| r as i32)
            })
            .collect();
        let rows = &self.rows;
        let world = BeamWorld {
            rows,
            hull_rows: &order,
            owner_rows: &owner_rows,
            relations: &self.relations,
            row_of: |id: i64| rows.body_ids.iter().position(|&b| b == id),
        };
        let (mut hits, mut draws) = (Vec::new(), Vec::new());
        for _ in 0..ticks {
            step(
                &mut self.beams,
                &mut self.owners,
                &self.owner_of,
                &world,
                DT,
                &mut self.lane,
                &mut hits,
                &mut draws,
            );
        }
        (hits, draws)
    }
}

const SHOOTER: (i64, Vector3, f64, u8, u32, u32) = (1, Vector3::ZERO, 50.0, 1, 0, LIVE);

#[test]
fn a_stations_beam_waits_for_the_latch_and_never_crosses_a_berth() {
    let scene = |free: Option<Vec<u32>>, clear: &[f64]| {
        let mut run = Run::new(rows_of(&[SHOOTER, (7, v(0.0, 0.0, -3000.0), 210.0, 1, 1, LIVE)], Some(hull())), pulsed());
        run.owners[0].free = free;
        run.owners[0].clear = crate::keep_clear::unpack(clear);
        run.steps(60).0.len()
    };
    assert_eq!(scene(Some(vec![1]), &[]), 1);
    assert_eq!(scene(Some(vec![]), &[]), 0, "nobody attacked it");
    let shots = |x: f64| scene(None, &[x, 0.0, -1000.0, 0.0, 0.0, -1.0, 0.0, 1.0, 0.0, 600.0, 100.0, 100.0]);
    assert_eq!((shots(0.0), shots(900.0)), (0, 1), "a berth in between, then one beside the line");
}

#[test]
fn a_pulse_charges_then_lands_once_on_a_hull_ahead_and_cools_for_its_cycle() {
    let rows = rows_of(
        &[SHOOTER, (7, v(0.0, 0.0, -3000.0), 210.0, 1, 1, LIVE)],
        Some(hull()),
    );
    let mut run = Run::new(rows, pulsed());
    let (hits, draws) = run.steps(60);
    assert_eq!(hits.len(), 1, "one pulse in a second: {hits:?}");
    assert_eq!(hits[0].hull, 1);
    assert_eq!(hits[0].damage, 100.0);
    assert_eq!(hits[0].volume, 0, "the box, the volume the line enters");
    assert!(
        (hits[0].point.z - (-2800.0)).abs() < 0.5,
        "on the box's near face: {:?}",
        hits[0].point
    );
    assert!(
        draws.iter().any(|d| d.phase == CHARGING),
        "it charges first"
    );
    assert_eq!(run.beams[0].phase, COOLING);
    let (more, _) = run.steps(60 * 7);
    assert!(more.is_empty(), "nothing more before its 8 s cycle");
    let (again, _) = run.steps(60 * 2);
    assert_eq!(
        again.len(),
        1,
        "the next pulse after the cycle and a charge"
    );
}

#[test]
fn a_sustained_beam_lands_every_tick_while_on_for_its_dps() {
    let rows = rows_of(
        &[SHOOTER, (2, v(0.0, 0.0, -2000.0), 200.0, 1, 1, LIVE)],
        None,
    );
    let mut run = Run::new(rows, sustained());
    let (hits, draws) = run.steps(60 * 5);
    assert_eq!(hits.len(), 180, "3 s on at 60 ticks a second");
    let total: f64 = hits.iter().map(|h| h.damage).sum();
    assert!((total - 120.0).abs() < 1e-6, "40 dps for 3 s: {total}");
    assert!(draws.iter().filter(|d| d.phase == FIRING).count() == 180);
    assert_eq!(run.beams[0].phase, COOLING);
    assert!(
        (run.beams[0].timer - (9.0 - 1.0)).abs() < 0.05,
        "its cycle less its time on, counted from the beam's end: {}",
        run.beams[0].timer
    );
}

#[test]
fn the_first_hull_on_the_line_takes_the_beam_friend_or_foe() {
    let rows = rows_of(
        &[
            SHOOTER,
            (2, v(0.0, 0.0, -4000.0), 200.0, 1, 1, LIVE),
            (3, v(0.0, 2.0, -1000.0), 10.0, 0, 2, LIVE),
        ],
        None,
    );
    let mut run = Run::new(rows, pulsed());
    let (hits, _) = run.steps(60);
    assert_eq!(hits.len(), 1);
    assert_eq!(hits[0].hull, 2, "the friendly fighter in the way stops it");
}

#[test]
fn the_arc_limits_what_it_takes_and_it_turns_at_its_rate() {
    // Abeam (90 deg off a 45 deg arc): never taken.
    let rows = rows_of(
        &[SHOOTER, (2, v(3000.0, 0.0, 0.0), 200.0, 1, 1, LIVE)],
        None,
    );
    let mut run = Run::new(rows, pulsed());
    let (hits, _) = run.steps(600);
    assert!(hits.is_empty(), "outside its arc");
    assert_eq!(run.beams[0].target, 0);
    // 30 deg off the bow, a small hull: it turns 4 deg/s, so it bears after about 7 s and not before 6.
    let at = v(
        1000.0 * 30f32.to_radians().sin(),
        0.0,
        -1000.0 * 30f32.to_radians().cos(),
    );
    let rows = rows_of(&[SHOOTER, (2, at, 5.0, 1, 1, LIVE)], None);
    let mut run = Run::new(rows, pulsed());
    let (early, _) = run.steps(60 * 6);
    assert!(early.is_empty(), "still turning");
    let (late, _) = run.steps(60 * 3);
    assert_eq!(late.len(), 1, "on target after turning");
}

#[test]
fn a_mount_that_stops_working_stops_its_beam_and_holds_fire() {
    let rows = rows_of(
        &[SHOOTER, (2, v(0.0, 0.0, -2000.0), 200.0, 1, 1, LIVE)],
        None,
    );
    let mut run = Run::new(rows, sustained());
    let (on, _) = run.steps(90);
    assert!(!on.is_empty());
    run.beams[0].works = false;
    let (off, draws) = run.steps(60 * 30);
    assert!(
        off.is_empty() && draws.is_empty(),
        "a lost mount draws and lands nothing"
    );
    assert_eq!(run.beams[0].phase, COOLING);
    run.beams[0].works = true;
    let (back, _) = run.steps(60 * 15);
    assert!(!back.is_empty(), "whole again, it fires after its cycle");
}

#[test]
fn a_half_rate_doubles_the_cooldown() {
    let rows = rows_of(
        &[SHOOTER, (2, v(0.0, 0.0, -2000.0), 200.0, 1, 1, LIVE)],
        None,
    );
    let mut run = Run::new(rows, pulsed());
    run.beams[0].rate = 0.5;
    let (first, _) = run.steps(60);
    assert_eq!(first.len(), 1);
    let (none, _) = run.steps(60 * 15);
    assert!(none.is_empty(), "16 s cooldown at half rate");
    let (next, _) = run.steps(60 * 2);
    assert_eq!(next.len(), 1);
}

#[test]
fn it_picks_by_what_its_side_perceives_so_a_disguised_enemy_is_left_alone() {
    // Body 2 is faction 1 (hostile) broadcasting faction 2 (friendly): left alone until it shows its colours.
    let disguised = LIVE | ((2 + 1) << FLAG_DISGUISE_SHIFT);
    let rows = rows_of(
        &[SHOOTER, (2, v(0.0, 0.0, -2000.0), 200.0, 1, 1, disguised)],
        None,
    );
    let mut run = Run::new(rows, pulsed());
    let (hits, _) = run.steps(120);
    assert!(hits.is_empty(), "it takes the disguised hull for a friend");
    run.rows.flags[1] = LIVE;
    let (hits, _) = run.steps(120);
    assert_eq!(hits.len(), 1, "revealed, it is beamed");
}

#[test]
fn capitals_come_before_fighters_and_an_order_before_both() {
    let rows = rows_of(
        &[
            SHOOTER,
            (2, v(0.0, 0.0, -500.0), 8.0, 0, 1, LIVE),
            (3, v(300.0, 0.0, -3000.0), 300.0, 1, 1, LIVE),
            (4, v(-300.0, 0.0, -3000.0), 300.0, 1, 1, LIVE),
        ],
        None,
    );
    let mut run = Run::new(rows, pulsed());
    run.steps(1);
    assert_eq!(
        run.beams[0].target, 3,
        "the nearer capital, not the fighter (ties to the earlier row)"
    );
    run.owners[0].order = 4;
    run.beams[0].target = 0;
    run.steps(1);
    assert_eq!(run.beams[0].target, 4, "the brain's order");
}

// A shooter with three small emitters side by side, a capital ahead and `fighters` nearer.
fn small_beams(fighters: &[Vector3]) -> Run {
    let mut bodies = vec![SHOOTER, (2, v(0.0, 0.0, -2500.0), 300.0, 1, 1, LIVE)];
    bodies.extend(fighters.iter().enumerate().map(|(k, &at)| (3 + k as i64, at, 8.0, 0, 1, LIVE)));
    let mut run = Run::new(rows_of(&bodies, None), BeamSpec { turn_rad_s: 40f64.to_radians(), cycle_s: 1.5, charge_s: 0.2, ..pulsed() });
    run.beams[0].small_craft = true;
    run.beams = vec![run.beams[0].clone(); 3];
    run.owner_of = vec![0; 3];
    run.owners[0].order = 2;
    run
}

#[test]
fn small_beams_take_fighters_first_and_part_among_them() {
    let mut run = small_beams(&[v(100.0, 0.0, -1000.0), v(-100.0, 0.0, -1500.0)]);
    run.steps(1);
    let held: Vec<i64> = run.beams.iter().map(|b| b.target).collect();
    assert_eq!(held, [3, 4, 3], "one each, then the nearer again, never the capital their brain ordered");
    run.beams[0].works = false;
    run.beams[2].target = 0;
    run.beams[2].phase = READY;
    run.beams[2].pick_wait = 0;
    run.steps(1);
    assert_eq!(run.beams[2].target, 3, "a dead mount's target is free");
}

#[test]
fn a_small_beam_takes_a_capital_for_want_of_fighters_and_leaves_it_for_one() {
    let mut run = small_beams(&[]);
    let (hits, _) = run.steps(60);
    assert_eq!(hits.len(), 3, "a pulse each");
    assert!(run.beams.iter().all(|b| b.target == 2));
    let held = run.beams.clone();
    run = small_beams(&[v(0.0, 0.0, -1000.0)]);
    run.beams = held;
    run.steps(120);
    assert!(run.beams.iter().all(|b| b.target == 3), "before its next shot");
}

#[test]
fn a_small_beam_keeps_to_the_target_its_pilot_selected() {
    let mut run = small_beams(&[v(0.0, 0.0, -1000.0)]);
    run.owners[0].fire.on_target = true;
    run.steps(1);
    assert!(run.beams.iter().all(|b| b.target == 2));
    run.steps(300);
    assert!(run.beams.iter().all(|b| b.target == 2), "a fighter in reach does not draw it off");
}

#[test]
fn a_hull_only_piece_stops_a_line_but_is_never_taken_as_a_target() {
    let mut rows = rows_of(
        &[
            SHOOTER,
            (2, v(0.0, 0.0, -1500.0), 100.0, 0, 1, LIVE),
            (3, v(0.0, 0.0, -3000.0), 300.0, 1, 1, LIVE),
        ],
        None,
    );
    rows.ids[1] = 2; // no marker: a capital's rotating section
    let mut run = Run::new(rows, pulsed());
    let (hits, _) = run.steps(60);
    assert_eq!(run.beams[0].target, 3, "the marked capital is the target");
    assert_eq!(hits.len(), 1);
    assert_eq!(hits[0].hull, 1, "the piece in the way stops the line");
}

#[test]
fn its_own_hull_never_stops_its_beam() {
    let rows = rows_of(
        &[
            (7, Vector3::ZERO, 210.0, 1, 0, LIVE),
            (2, v(0.0, 0.0, -3000.0), 200.0, 1, 1, LIVE),
        ],
        Some(hull()),
    );
    let mut run = Run::new(rows, pulsed());
    run.beams[0].owner = 7;
    run.owners[0].body = 7;
    run.owners[0].bodies = vec![7];
    let (hits, _) = run.steps(60);
    assert_eq!(hits.len(), 1);
    assert_eq!(hits[0].hull, 1, "it passes through its own volumes");
}

// A shooter with a hull of its own (`hull`, body 7) whose emitter hangs 20 m under it, looks down and swings almost all round.
fn wide_swing(target: Vector3, spec: BeamSpec) -> Run {
    let rows = rows_of(&[(7, Vector3::ZERO, 250.0, 1, 0, LIVE), (2, target, 30.0, 1, 1, LIVE)], Some(hull()));
    let mut run = Run::new(rows, spec);
    run.owners[0].body = 7;
    run.owners[0].bodies = vec![7];
    let mut beam = Beam::new(7, v(0.0, -20.0, 0.0), v(0.0, -1.0, 0.0), 175f64.to_radians(), spec);
    beam.past_own_hull = true;
    run.beams[0] = beam;
    run
}

#[test]
fn an_emitter_that_swings_past_its_own_hull_takes_nothing_behind_it() {
    let wide = BeamSpec { turn_rad_s: 3.0, ..pulsed() };
    assert!(!wide_swing(v(0.0, -3000.0, 0.0), wide).steps(120).0.is_empty(), "below: nothing in the way");
    assert!(!wide_swing(v(3000.0, 100.0, 0.0), wide).steps(120).0.is_empty(), "abeam and a little above: past the hull's side");
    let mut above = wide_swing(v(600.0, 3000.0, 0.0), wide);
    assert!(above.steps(120).0.is_empty(), "above: the ship itself is in the way");
    assert_eq!(above.beams[0].target, 0, "so it does not hold it");
    above.beams[0].past_own_hull = false;
    assert!(!above.steps(120).0.is_empty(), "an emitter whose arc is taken as clear asks nothing");
}

#[test]
fn a_beam_that_sweeps_onto_its_own_hull_goes_off_and_burns_no_hole_in_it() {
    let mut run = wide_swing(v(3000.0, -200.0, 0.0), BeamSpec { turn_rad_s: 3.0, on_s: 6.0, ..sustained() });
    let mut lit = 0;
    for tick in 0..300 {
        // The target goes over the ship's back and down its far side.
        let t = f64::from(tick - 90).clamp(0.0, 180.0).to_radians();
        run.rows.positions[1] = v((3000.0 * t.cos()) as f32, (3000.0 * t.sin()) as f32 - 200.0, 0.0);
        let (hits, draws) = run.steps(1);
        for d in draws.iter().filter(|d| d.phase == FIRING) {
            lit += 1;
            assert!(!enters_body(&run.rows, 7, Some(0), d.from, d.to), "tick {tick}: the beam goes through its own ship");
        }
        assert!(hits.iter().all(|h| h.hull == 1));
        let overhead = (80.0..=100.0).contains(&t.to_degrees());
        assert!(!overhead || hits.is_empty(), "tick {tick}: its own hull is between them");
    }
    assert!(lit > 10, "it was on ({lit} ticks)");
}

#[test]
fn a_ship_out_of_the_rows_holds_its_beams() {
    let rows = rows_of(&[(2, v(0.0, 0.0, -2000.0), 200.0, 1, 1, LIVE)], None);
    let mut run = Run::new(rows, pulsed());
    let (hits, draws) = run.steps(120);
    assert!(hits.is_empty() && draws.is_empty());
    assert_eq!(run.beams[0].phase, READY);
}

#[test]
fn turned_moves_at_most_its_angle_and_lands_on_the_goal() {
    let a = v(0.0, 0.0, -1.0);
    let b = v(1.0, 0.0, 0.0);
    let t = turned(a, b, 0.1);
    assert!((f64::from(dot(t, a)).acos() - 0.1).abs() < 1e-5);
    assert_eq!(turned(a, b, 2.0), b);
    let back = turned(a, v(0.0, 0.0, 1.0), 0.2);
    assert!(
        (f64::from(dot(back, a)).acos() - 0.2).abs() < 1e-4,
        "opposite turns too"
    );
}

#[test]
fn the_same_rows_give_the_same_beams_every_run() {
    let make = || {
        let rows = rows_of(
            &[
                SHOOTER,
                (2, v(100.0, 0.0, -2000.0), 200.0, 1, 1, LIVE),
                (3, v(-40.0, 5.0, -900.0), 9.0, 0, 1, LIVE),
            ],
            None,
        );
        let mut run = Run::new(rows, sustained());
        run.steps(60 * 20)
    };
    assert_eq!(make(), make());
}

// M10-T14 review: a disabled capital is taken last, and one held gives way to a live one on the next pick beat.
#[test]
fn a_disabled_capital_comes_after_every_live_hull_and_gives_way_to_one() {
    let bodies = [
        SHOOTER,
        (2, v(0.0, 0.0, -2000.0), 300.0, 1, 1, LIVE | FLAG_DISABLED),
        (3, v(300.0, 0.0, -3000.0), 8.0, 0, 1, LIVE),
    ];
    let mut run = Run::new(rows_of(&bodies, None), pulsed());
    run.steps(1);
    assert_eq!(run.beams[0].target, 3, "a live fighter before a disabled capital");
    let mut held = Run::new(rows_of(&bodies[..2], None), pulsed());
    held.steps(1);
    assert_eq!(held.beams[0].target, 2, "nothing live: the disabled hull");
    held.rows = rows_of(&bodies, None);
    held.steps(600); // past its charge and 8 s cycle, ready again
    assert_eq!(held.beams[0].target, 3, "a live hull in reach takes its place");
}

// A pair of beams locked ahead 80 m either side of the middle line, crossing no nearer than 500 m.
fn crossing_pair(target: Vector3, spec: BeamSpec) -> Run {
    let mut run = Run::new(rows_of(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, target, 10.0, 0, 1, LIVE)], None), spec);
    run.beams = [80.0, -80.0]
        .iter()
        .map(|&x| {
            let mut b = Beam::new(1, v(x, 5.0, -10.0), v(0.0, 0.0, -1.0), 25f64.to_radians(), spec);
            b.crossing = Some(Crossing { nearest_m: 500.0, apart: Vector3::ZERO, to_point: false });
            b
        })
        .collect();
    run.owner_of = vec![0; 2];
    run
}

#[test]
fn locked_beams_cross_at_the_targets_range_and_follow_it_every_tick() {
    let mut run = crossing_pair(v(0.0, 5.0, -4000.0), sustained());
    let mut on = 0;
    for _ in 0..200 {
        let (hits, draws) = run.steps(1);
        on += hits.len();
        for d in draws.iter().filter(|d| d.phase == FIRING) {
            assert!(d.hit, "both lines on the target each tick");
        }
        run.rows.positions[1].z += 10.0; // closing at 600 m/s
    }
    assert!(on >= 240, "two beams on for their time: {on}");
}

#[test]
fn a_beam_told_to_aim_at_the_end_of_a_broadside_hull_fires_again_and_again() {
    // A hull 1 000 m long lies across the line 4.5 km ahead, a solid block at each end of it.
    let block = |x: f64| [0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, x, 0.0, 0.0, 40.0, 40.0, 40.0];
    let hull = from_packed(&[block(-460.0), block(460.0)].concat(), 0.0);
    let mut run = Run::new(rows_of(&[SHOOTER, (7, v(0.0, 0.0, -4500.0), 520.0, 1, 1, LIVE)], Some(hull)), pulsed());
    run.owners[0].order = 7;
    for x in [460.0, -460.0] {
        run.owners[0].order_aim = Some(v(x, 0.0, 0.0));
        let (hits, _) = run.steps(40 * 60);
        assert!(hits.len() >= 4, "{} pulses in 40 s at x {x}", hits.len());
        assert!(hits.iter().all(|h| (h.point.x - x).abs() < 45.0), "every one on that end");
    }
}

#[test]
fn a_beam_waits_until_it_lies_on_the_point_it_is_told_to_hit() {
    // Its line crosses the hull's middle on the way: not there yet.
    let mut run = Run::new(rows_of(&[SHOOTER, (7, v(0.0, 0.0, -2000.0), 520.0, 1, 1, LIVE)], Some(hull())), pulsed());
    run.owners[0].order = 7;
    run.owners[0].order_aim = Some(v(350.0, 0.0, 0.0)); // 10 degrees off, 4 a second
    run.steps(130);
    assert_eq!(run.beams[0].phase, READY);
    run.steps(30);
    assert_eq!(run.beams[0].phase, CHARGING);
}

#[test]
fn a_locked_beam_with_no_target_is_parallel_and_waits_for_its_line() {
    // Off the bow by more than its size: held, charged at most, never fired; then the helm brings it on.
    let mut run = crossing_pair(v(300.0, 5.0, -3000.0), pulsed());
    assert!(run.steps(120).0.is_empty());
    assert_eq!(run.beams[0].target, 2);
    run.rows.positions[1] = v(0.0, 5.0, -3000.0);
    assert_eq!(run.steps(60).0.len(), 2);
    run.rows.positions[1] = v(0.0, 5.0, 3000.0);
    run.steps(1);
    assert_eq!((run.beams[0].target, run.beams[0].aim), (0, v(0.0, 0.0, -1.0)));
}

#[test]
fn a_locked_beam_stays_at_the_nearest_crossing_for_a_nearer_target() {
    let mut run = crossing_pair(v(0.0, 5.0, -300.0), pulsed());
    assert!(run.steps(120).0.is_empty(), "the lines pass either side of it");
    assert_eq!(run.beams[0].aim, cross_k::direction(run.beams[0].local_at, Some(500.0)));
}

#[test]
fn beams_on_the_trigger_burn_while_switched_on_and_parallel_with_no_target() {
    let mut run = crossing_pair(v(0.0, 5.0, -2000.0), pulsed());
    let pull = |run: &mut Run, held: bool, target: i64| {
        for b in &mut run.beams {
            b.trigger = Some(OnTrigger { mode: 2, held, target, ..OnTrigger::default() });
        }
    };
    pull(&mut run, false, 2);
    assert!(run.steps(120).1.is_empty(), "an enemy on the line is the pilot's business");
    run.rows.positions[1] = v(0.0, 0.0, -2000.0);
    pull(&mut run, true, 2);
    let crossed = run.steps(120).0;
    assert!(crossed.len() > 200 && crossed.iter().all(|h| h.hull == 1), "both cross on the selected target: {}", crossed.len());
    let mut run = crossing_pair(v(0.0, 5.0, -2000.0), pulsed());
    pull(&mut run, true, 0);
    let (hits, draws) = run.steps(120);
    assert!(hits.is_empty(), "the lines pass either side");
    assert_eq!(draws.iter().filter(|d| d.phase == FIRING).count(), 240, "but they burn, from the first tick on");
    assert!(run.beams.iter().all(|b| b.aim == v(0.0, 0.0, -1.0)));
}

#[test]
fn beams_on_the_trigger_meet_in_one_point_ahead_at_the_selected_targets_distance() {
    let straight = v(0.0, 0.0, -1.0);
    for (at, crosses) in [(v(0.0, 5.0, -2000.0), Some(2000.0)), (v(1990.0, 0.0, -200.0), Some(2000.0)), (v(100.0, 0.0, -20.0), Some(102.0)), (v(0.0, 0.0, 2000.0), None)] {
        let mut run = crossing_pair(at, pulsed());
        run.beams[1].crossing = None; // one that turns by itself
        run.beams[1].arc_cos = 0.866;
        for b in &mut run.beams {
            b.trigger = Some(OnTrigger { mode: 2, held: true, target: 2, ..OnTrigger::default() });
        }
        run.steps(600);
        for (k, b) in run.beams.iter().enumerate() {
            let near = k == 1 && crosses == Some(102.0);
            let wanted = if near { straight } else { cross_k::toward(b.local_at, crosses) };
            assert!(length(sub(b.aim, wanted)) < 1e-3, "{at:?}, {k}: {:?}, not {wanted:?} (out of its arc: parallel)", b.aim);
        }
    }
}

#[test]
fn a_swinging_beam_on_the_trigger_turns_on_the_selected_target_inside_its_arc_only() {
    // The arc is 45 degrees to a side.
    for (at, target, turns) in [(v(1000.0, 200.0, -3000.0), 2, true), (v(1000.0, 200.0, -3000.0), 0, false), (v(3000.0, 0.0, -1000.0), 2, false), (v(0.0, 0.0, 3000.0), 2, false)] {
        let mut run = Run::new(rows_of(&[SHOOTER, (2, at, 50.0, 0, 1, LIVE)], None), pulsed());
        run.beams[0].trigger = Some(OnTrigger { mode: 2, held: false, target, ..OnTrigger::default() });
        run.beams[0].swings = true;
        run.steps(420);
        let wanted = if turns { normalized(sub(at, run.beams[0].local_at)) } else { v(0.0, 0.0, -1.0) };
        assert!(length(sub(run.beams[0].aim, wanted)) < 1e-4, "{at:?}, {target}: {:?}", run.beams[0].aim);
        run.beams[0].switch(true);
        assert_eq!(!run.steps(5).0.is_empty(), turns, "{at:?}, {target}: it strikes the target itself");
    }
}

#[test]
fn a_swinging_beam_with_a_wide_arc_takes_a_selected_target_astern_too() {
    let at = v(300.0, 400.0, 3000.0);
    for (swings, half_deg, turns) in [(true, 180f64, true), (true, 100.0, false), (false, 180.0, false)] {
        let mut run = Run::new(rows_of(&[SHOOTER, (2, at, 50.0, 0, 1, LIVE)], None), pulsed());
        let b = &mut run.beams[0];
        (b.swings, b.arc_cos) = (swings, libm::cos(half_deg.to_radians()));
        b.trigger = Some(OnTrigger { mode: 2, held: false, target: 2, ..OnTrigger::default() });
        run.steps(3000);
        let wanted = if turns { normalized(sub(at, run.beams[0].local_at)) } else { v(0.0, 0.0, -1.0) };
        assert!(length(sub(run.beams[0].aim, wanted)) < 1e-4, "{swings}, {half_deg}: {:?}", run.beams[0].aim);
        let sight_m = run.owners[0].pilots.sight().0;
        assert!((sight_m - if swings { f64::from(length(at)) } else { 0.0 }).abs() < 1.0, "{swings}, {half_deg}: the sight at {sight_m} m");
        run.beams[0].switch(true);
        assert_eq!(!run.steps(5).0.is_empty(), turns, "{swings}, {half_deg}: it strikes the target");
    }
}

#[test]
fn a_beam_on_the_trigger_whose_own_hull_stands_before_the_point_stays_parallel() {
    for (range, clear) in [(240.0, false), (1500.0, true)] {
        let rows = rows_of(&[(7, Vector3::ZERO, 250.0, 1, 0, LIVE), (2, v(0.0, 0.0, -range), 30.0, 1, 1, LIVE)], Some(hull()));
        let mut run = Run::new(rows, pulsed());
        (run.owners[0].body, run.owners[0].bodies) = (7, vec![7]);
        let mut beam = Beam::new(7, v(0.0, 30.0, 0.0), v(0.0, 0.0, -1.0), 25f64.to_radians(), pulsed());
        beam.crossing = Some(Crossing { nearest_m: 500.0, apart: Vector3::ZERO, to_point: false });
        beam.trigger = Some(OnTrigger { mode: 2, held: true, target: 2, ..OnTrigger::default() });
        run.beams[0] = beam;
        run.steps(60);
        let wanted = cross_k::toward(v(0.0, 30.0, 0.0), clear.then_some(f64::from(range)));
        assert!(length(sub(run.beams[0].aim, wanted)) < 1e-4, "{range} m: {:?}", run.beams[0].aim);
    }
}

#[test]
fn a_swinging_beam_on_the_trigger_stays_parallel_while_its_own_hull_stands_before_its_target() {
    for (at, clear) in [(v(0.0, -400.0, -300.0), false), (v(0.0, 400.0, -300.0), true)] {
        let rows = rows_of(&[(7, Vector3::ZERO, 250.0, 1, 0, LIVE), (2, at, 30.0, 1, 1, LIVE)], Some(hull()));
        let mut run = Run::new(rows, pulsed());
        (run.owners[0].body, run.owners[0].bodies) = (7, vec![7]);
        let mut beam = Beam::new(7, v(0.0, 30.0, 0.0), v(0.0, 0.0, -1.0), 170f64.to_radians(), pulsed());
        (beam.swings, beam.past_own_hull) = (true, true);
        beam.trigger = Some(OnTrigger { mode: 2, held: false, target: 2, ..OnTrigger::default() });
        run.beams[0] = beam;
        run.steps(1200);
        let wanted = if clear { normalized(sub(at, v(0.0, 30.0, 0.0))) } else { v(0.0, 0.0, -1.0) };
        assert!(length(sub(run.beams[0].aim, wanted)) < 1e-4, "{at:?}: {:?}", run.beams[0].aim);
    }
}

// One beam on the trigger with an enemy big hull on its line, 2 km ahead.
fn piloted(spec: BeamSpec) -> Run {
    let mut run = Run::new(rows_of(&[SHOOTER, (2, v(0.0, 0.0, -2000.0), 200.0, 1, 1, LIVE)], None), spec);
    run.beams[0].trigger = Some(OnTrigger { mode: 2, held: false, target: 2, ..OnTrigger::default() });
    run
}

fn landed(hits: &[BeamHit]) -> f64 {
    hits.iter().map(|h| h.damage).sum()
}

#[test]
fn a_full_charge_does_one_cycles_damage_and_then_the_beam_stays_off() {
    for (spec, whole) in [(pulsed(), pulsed().damage), (sustained(), sustained().dps * sustained().on_s)] {
        let mut run = piloted(spec);
        run.beams[0].switch(true);
        let (hits, draws) = run.steps((spec.burn_s() * 60.0).ceil() as usize + 2);
        assert!((landed(&hits) - whole).abs() < 1e-6 * whole, "{} of {whole}", landed(&hits));
        assert!(draws.iter().all(|d| d.phase == FIRING), "drawn as a steady beam");
        assert!(!run.beams[0].trigger.is_some_and(|t| t.held), "empty: off");
        assert!(run.steps(600).0.is_empty(), "until it is switched on again");
        assert_eq!(run.beams[0].charge, 1.0, "full by then");
    }
}

#[test]
fn a_full_charge_burns_for_the_standard_five_seconds_and_a_quick_emitters_for_less() {
    assert_eq!(pulsed().burn_s(), BEAM_MAX_ON_S);
    assert_eq!(sustained().burn_s(), BEAM_MAX_ON_S);
    assert_eq!(BeamSpec { cycle_s: 6.0, ..pulsed() }.burn_s(), BEAM_MAX_ON_S, "the White Star's");
    let quick = BeamSpec { cycle_s: 1.4, ..pulsed() };
    assert!(quick.burn_s() < quick.cycle_s, "it still has to fill up");
}

#[test]
fn a_part_of_a_charge_fires_at_once_and_an_empty_one_does_not() {
    let mut run = piloted(pulsed());
    run.beams[0].switch(true);
    run.steps(30);
    run.beams[0].switch(false);
    let left = run.beams[0].charge;
    assert!(left > 0.0 && left < 1.0);
    assert!(run.steps(6).0.is_empty(), "off");
    assert!(run.beams[0].charge > left, "filling up");
    run.beams[0].switch(true);
    assert_eq!(run.steps(6).0.len(), 6, "on again from the next tick, far from full");
    run.beams[0].charge = 0.0;
    run.beams[0].switch(false);
    run.beams[0].switch(true);
    assert!(run.steps(1).0.is_empty(), "nothing left to fire");
}

#[test]
fn no_way_of_switching_lands_more_than_a_beam_that_fires_by_itself() {
    for spec in [pulsed(), sustained()] {
        let minute = 60 * 60;
        let mut alone = piloted(spec);
        alone.beams[0].trigger = None;
        let by_itself = landed(&alone.steps(minute).0);
        for every in [1, 20, 200, 700] {
            let mut run = piloted(spec);
            let mut hits = Vec::new();
            for _ in 0..minute / every {
                let on = run.beams[0].trigger.is_some_and(|t| !t.held);
                run.beams[0].switch(on);
                hits.extend(run.steps(every).0);
            }
            let one = spec.whole_damage();
            assert!(landed(&hits) <= by_itself + 1.01 * one, "every {every} ticks: {} against {by_itself}", landed(&hits));
        }
    }
}

#[test]
fn a_lost_mount_switches_its_beam_off_and_keeps_its_charge() {
    let mut run = piloted(sustained());
    run.beams[0].switch(true);
    run.steps(30);
    let left = run.beams[0].charge;
    run.beams[0].works = false;
    assert!(run.steps(10).1.is_empty());
    run.beams[0].switch(true);
    run.beams[0].works = true;
    assert!(run.steps(1).0.is_empty(), "it works again, but its pilot has to switch it on");
    assert!(left < 1.0 && (run.beams[0].charge - left).abs() < 0.01);
}

#[test]
fn a_cease_fire_stops_a_beam_at_once_and_its_emitter_keeps_tracking() {
    let rows = rows_of(&[SHOOTER, (2, v(0.0, 0.0, -2000.0), 200.0, 1, 1, LIVE)], None);
    let mut run = Run::new(rows, sustained());
    assert!(!run.steps(90).0.is_empty(), "on");
    run.owners[0].fire.cease = true;
    let (hits, draws) = run.steps(1);
    assert!(hits.is_empty() && draws.is_empty(), "off on the next tick");
    assert_eq!(run.beams[0].phase, COOLING);
    run.rows.positions[1] = v(1000.0, 0.0, -2000.0);
    let (hits, draws) = run.steps(60 * 20);
    assert!(hits.is_empty() && draws.is_empty(), "nothing, charged or not");
    assert_eq!((run.beams[0].phase, run.beams[0].target), (READY, 2));
    assert!(run.beams[0].aim.x > 0.4, "it has followed its target: {:?}", run.beams[0].aim);
    run.owners[0].fire.cease = false;
    assert!(!run.steps(70).0.is_empty(), "free again, it charges and fires at once");
}

#[test]
fn a_cease_fire_ends_a_charge_and_leaves_the_trigger_alone() {
    let mut run = Run::new(rows_of(&[SHOOTER, (2, v(0.0, 0.0, -2000.0), 200.0, 1, 1, LIVE)], None), pulsed());
    run.steps(10);
    assert_eq!(run.beams[0].phase, CHARGING);
    run.owners[0].fire.cease = true;
    run.steps(1);
    assert_eq!(run.beams[0].phase, READY);
    run.beams[0].trigger = Some(OnTrigger { mode: 2, held: true, target: 2, ..OnTrigger::default() });
    assert_eq!(run.steps(60).0.len(), 60);
}

#[test]
fn a_ready_beam_leaves_its_target_for_the_one_its_pilot_selected() {
    let bodies = [SHOOTER, (2, v(-300.0, 0.0, -3000.0), 100.0, 1, 1, LIVE), (3, v(300.0, 0.0, -3000.0), 100.0, 1, 1, LIVE)];
    for (pilots, held) in [(false, 2), (true, 3)] {
        let mut run = Run::new(rows_of(&bodies, None), pulsed());
        run.steps(1);
        assert_eq!(run.beams[0].target, 2);
        run.owners[0].order = 3;
        run.owners[0].fire.on_target = pilots;
        run.steps(60 * 9);
        assert_eq!(run.beams[0].target, held, "only its pilot's order takes it off a target that still bears");
    }
}

#[test]
fn a_beam_waits_for_a_friend_in_its_line_and_lights_once_it_is_clear() {
    let friend = (3, v(0.0, 0.0, -1500.0), 8.0, 0, 0, LIVE);
    let rows = rows_of(&[SHOOTER, (7, v(0.0, 0.0, -3000.0), 210.0, 1, 1, LIVE), friend], Some(hull()));
    let mut run = Run::new(rows, pulsed());
    run.lane.begin(true);
    let (hits, _) = run.steps(300);
    assert!(hits.is_empty() && run.beams[0].wait.held > 200, "{:?}", run.beams[0].wait);
    run.rows.positions[2].x = 60.0;
    run.lane.begin(true);
    assert_eq!(run.steps(60).0.iter().map(|h| h.hull).collect::<Vec<_>>(), [1]);
}

#[test]
fn a_beam_on_the_trigger_fires_through_a_friend() {
    let friend = (3, v(0.0, 0.0, -1500.0), 8.0, 0, 0, LIVE);
    let rows = rows_of(&[SHOOTER, (7, v(0.0, 0.0, -3000.0), 210.0, 1, 1, LIVE), friend], Some(hull()));
    let mut run = Run::new(rows, pulsed());
    run.beams[0].trigger = Some(OnTrigger { mode: 2, held: true, target: 7, ..OnTrigger::default() });
    run.lane.begin(true);
    let hits = run.steps(60).0;
    assert!(hits.len() == 60 && hits.iter().all(|h| h.hull == 2), "the friend takes it");
}

#[test]
fn a_sustained_beam_goes_off_for_a_friend_and_keeps_the_rest_of_its_time() {
    let rows = rows_of(&[SHOOTER, (7, v(0.0, 0.0, -3000.0), 210.0, 1, 1, LIVE), (3, v(300.0, 0.0, -1500.0), 8.0, 0, 0, LIVE)], Some(hull()));
    let mut run = Run::new(rows.clone(), sustained());
    let whole = run.steps(600).0.len();
    let mut run = Run::new(rows, sustained());
    let mut hits = Vec::new();
    for t in 0..600 {
        run.rows.positions[2].x = if (90..150).contains(&t) { 0.0 } else { 300.0 };
        run.lane.begin(true);
        let landed = run.steps(1).0;
        assert!(landed.is_empty() || !(90..150).contains(&t), "off while the friend is there (tick {t})");
        hits.extend(landed);
    }
    assert!(whole > 60 && hits.len().abs_diff(whole) <= 1, "{} of {whole} ticks on", hits.len());
    assert!(hits.iter().all(|h| h.hull == 1));
}

#[test]
fn a_friend_past_the_target_counts_only_for_a_beam_that_misses_it() {
    let rows = rows_of(&[SHOOTER, (7, v(0.0, 0.0, -3000.0), 210.0, 1, 1, LIVE), (3, v(0.0, 0.0, -5000.0), 8.0, 0, 0, LIVE)], Some(hull()));
    let mut run = Run::new(rows, pulsed());
    run.lane.begin(true);
    assert_eq!(run.steps(60).0.len(), 1, "the hull stops it");
    // One that passes the hull runs on to its full range: the target drifts out of the line while the beam charges, which then
    // charges anew, as it does not lie on it any more.
    let mut run = Run::new(run.rows, BeamSpec { turn_rad_s: 0.0, ..pulsed() });
    run.lane.begin(true);
    run.steps(2);
    assert_eq!(run.beams[0].phase, CHARGING);
    run.rows.positions[1].x = 300.0;
    run.lane.begin(true);
    assert!(run.steps(60).0.is_empty() && run.beams[0].wait.held == 1);
}

#[test]
fn a_blocked_beam_takes_another_target_with_a_clear_line() {
    let rows = rows_of(
        &[SHOOTER, (7, v(0.0, 0.0, -3000.0), 210.0, 1, 1, LIVE), (8, v(1500.0, 0.0, -3000.0), 210.0, 1, 1, LIVE), (3, v(0.0, 0.0, -1500.0), 8.0, 0, 0, LIVE)],
        Some(hull()),
    );
    let mut run = Run::new(rows, pulsed());
    run.owners[0].order = 7;
    run.lane.begin(true);
    // It turns 4 degrees a second and the other lies 27 degrees round.
    let (hits, _) = run.steps(900);
    assert_eq!(hits.iter().map(|h| h.hull).collect::<Vec<_>>(), [2]);
    run.rows.positions[3].x = -300.0;
    run.lane.begin(true);
    let (hits, _) = run.steps(1200);
    assert_eq!(hits.last().map(|h| h.hull), Some(1), "back on its order once that line is clear: {hits:?}");
}

// A far capital (row 1, body 7) 3 km ahead of the shooter and its drum, body 8, `nearer_m` this side of it.
fn far_ship(nearer_m: f32) -> Rows {
    let mut rows = rows_of(&[SHOOTER, (7, v(0.0, 0.0, -3000.0), 210.0, 1, 1, FLAG_TIER)], Some(hull()));
    let mut drum = hull();
    drum.named_by = 7;
    rows.surfaces = Some(Arc::new(HashMap::from([(7, Arc::new(hull())), (8, Arc::new(drum))])));
    rows.far_parts.push(FarPart { body: 8, hull: 1008, basis: Basis::IDENTITY, origin: v(0.0, 0.0, -3000.0 + nearer_m), velocity: Vector3::ZERO });
    rows
}

#[test]
fn a_beam_stops_on_the_drum_of_a_far_ship_and_names_it() {
    let mut run = Run::new(far_ship(500.0), pulsed());
    let (hits, draws) = run.steps(60);
    assert_eq!(hits.len(), 1, "it lands once: {hits:?}");
    let met = run.rows.hull_at(hits[0].hull);
    assert_eq!((met.body, met.hull, hits[0].volume), (8, 1008, 0), "on the drum, not the hull behind it");
    assert!((hits[0].point.z + 2300.0).abs() < 0.5, "at the drum's near end (z {})", hits[0].point.z);
    assert!(draws.iter().any(|d| d.hit && d.to == hits[0].point), "and is drawn no farther");
    // With the drum behind the hull it lands on the hull, a row.
    let mut run = Run::new(far_ship(-500.0), pulsed());
    let (hits, _) = run.steps(60);
    assert_eq!(hits.iter().map(|h| h.hull).collect::<Vec<_>>(), [1]);
}

#[test]
fn a_far_ships_beam_passes_through_its_own_drum() {
    let mut rows = far_ship(500.0);
    rows.surfaces = rows.surfaces.map(|all| {
        let mut all = (*all).clone();
        let mut own = hull();
        own.named_by = 1;
        all.insert(6, Arc::new(own));
        Arc::new(all)
    });
    rows.far_parts.insert(0, FarPart { body: 6, hull: 1006, basis: Basis::IDENTITY, origin: v(0.0, 0.0, -300.0), velocity: Vector3::ZERO });
    let mut run = Run::new(rows, pulsed());
    run.owners[0].bodies = vec![1, 6];
    let (hits, _) = run.steps(60);
    assert_eq!(hits.iter().map(|h| run.rows.hull_at(h.hull).body).collect::<Vec<_>>(), [8]);
}

#[test]
fn a_locked_beam_lies_on_its_far_target_when_its_line_meets_only_the_drum() {
    let mut rows = far_ship(500.0);
    rows.far_parts[0].origin.x = 300.0;
    let order: Vec<u32> = vec![0, 1];
    let world = BeamWorld {
        rows: &rows,
        hull_rows: &order,
        owner_rows: &[0],
        relations: &table(),
        row_of: |id: i64| rows.body_ids.iter().position(|&b| b == id),
    };
    let ahead = v(0.0, 0.0, -1.0);
    assert!(line_meets(&world, 1, v(300.0, 0.0, 0.0), ahead, 8000.0), "past the hull, on the drum");
    assert!(!line_meets(&world, 1, v(150.0, 0.0, 0.0), ahead, 8000.0), "between the two");
}
