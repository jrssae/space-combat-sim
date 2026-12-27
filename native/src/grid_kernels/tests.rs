// The station grid's kernels (M7-T07, D75): each gun kind's pick, the latch, the interceptor's choice and reach, beams
// immune, the station's hull blocking its guns, the drum's skin speed in a shot.
use std::collections::HashMap;
use std::f64::consts::FRAC_PI_2;
use std::sync::Arc;

use super::*;
use crate::kernels::contact::sorted_cells_into;
use crate::rows::{FLAG_HULL_ACTIVE, FLAG_RIGID, ROLE_SURFACE, Surface};
use crate::relations::NEUTRAL;
use crate::turret_kernels::PICK_REACH;

mod capitals;

const STATION: i64 = 100;
const KIND_BEAM: u8 = 8;
// Factions: 0 the station's people, 1 raiders (hostile), 2 a second hostile people, 3 neutral.
const STRIDE: usize = 4;

fn table() -> Arc<Relations> {
    let (f, n, h) = (FRIENDLY, NEUTRAL, HOSTILE);
    let table = [
        f, h, h, n, //
        h, f, h, h, //
        h, h, f, h, //
        n, h, h, f,
    ];
    Arc::new(Relations::new(STRIDE, &table).expect("four factions"))
}

// The station: one box 100 m across and 1 000 m long about its origin, spinning at `spin` about +z.
fn station_surface(spin: f64) -> Surface {
    let p = vec![0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 50.0, 50.0, 500.0];
    surface::from_packed(&p, spin)
}

// Row 0 the station (a big hull, no rigid body), then a ship per `(body, faction, at, capital)`.
fn rows_with(ships: &[(i64, u32, Vector3, bool)], spin: f64) -> Rows {
    let mut map = HashMap::new();
    map.insert(STATION, Arc::new(station_surface(spin)));
    let mut rows = Rows {
        body_ids: vec![STATION],
        ids: vec![STATION],
        positions: vec![Vector3::ZERO],
        velocities: vec![Vector3::ZERO],
        bases: vec![Basis::IDENTITY],
        radii: vec![510.0],
        rigid: vec![false],
        is_static: vec![false],
        is_mine: vec![false],
        reach: vec![0.0],
        faction_ix: vec![0],
        flags: vec![FLAG_HULL_ACTIVE],
        kinds: vec![6],
        roles: vec![ROLE_SURFACE],
        surfaces: Some(Arc::new(map)),
        ..Rows::default()
    };
    for &(body, faction, at, capital) in ships {
        rows.body_ids.push(body);
        rows.ids.push(body);
        rows.positions.push(at);
        rows.velocities.push(Vector3::ZERO);
        rows.bases.push(Basis::IDENTITY);
        rows.radii.push(if capital { 200.0 } else { 8.0 });
        rows.rigid.push(true);
        rows.is_static.push(false);
        rows.is_mine.push(false);
        rows.reach.push(0.0);
        rows.faction_ix.push(faction);
        rows.flags.push(FLAG_RIGID | FLAG_HULL_ACTIVE);
        rows.kinds.push(if capital { KIND_CAPITAL } else { 0 });
        rows.roles.push(0);
    }
    rows
}

fn finder(rows: &Rows) -> impl Fn(i64) -> i64 + '_ {
    move |b| rows.body_ids.iter().position(|&x| x == b).map_or(-1, |r| r as i64)
}

// A gun on top of the station, its base facing up.
fn gun(kind: u8, range_m: f64) -> PickMount {
    PickMount {
        slot: 0,
        stamp: 1,
        body: STATION,
        faction_ix: 0,
        local: Vector3::new(0.0, 52.0, 0.0),
        up: Vector3::new(0.0, 1.0, 0.0),
        min_elevation: (-10_f64).to_radians(),
        reach_m: range_m * PICK_REACH,
        kind,
        line_lift_m: tk::LINE_LIFT_M,
        limits: None,
        only: 0,
        lead: None,
        avoid: 0,
    }
}

fn grid_of(rows: &Rows) -> Grid {
    let mut grid = Grid { cell_m: 5000.0, ..Grid::default() };
    sorted_cells_into(&rows.positions, grid.cell_m, &mut grid.cells);
    grid
}

fn pick_with(rows: &Rows, m: &PickMount, latch: &Latch) -> i64 {
    let grid = grid_of(rows);
    let (mut query, mut found) = (Query::default(), Vec::new());
    let surface_rows = vec![0_usize];
    let relations = table();
    let mut ctx = PickCtx {
        relations: &relations,
        latch,
        surface_rows: &surface_rows,
        grid: &grid,
        query: &mut query,
        found: &mut found,
    };
    pick(rows, &finder(rows), m, &mut ctx)
}

fn free_against(sides: &[u32]) -> Latch {
    let mut latch = Latch::default();
    for &s in sides {
        latch.set(0, s);
    }
    latch
}

#[test]
fn the_guns_hold_fire_until_the_latch_frees_them() {
    let rows = rows_with(&[(1, 1, Vector3::new(0.0, 900.0, 0.0), false)], 0.0);
    assert_eq!(pick_with(&rows, &gun(MOUNT_LIGHT, 3000.0), &Latch::default()), 0, "never first");
    assert_eq!(pick_with(&rows, &gun(MOUNT_LIGHT, 3000.0), &free_against(&[1])), 1);
    assert_eq!(pick_with(&rows, &gun(MOUNT_LIGHT, 3000.0), &free_against(&[2])), 0, "free against another side only");
}

#[test]
fn a_light_turret_takes_the_nearest_fighter_first_and_a_capital_when_none_is_in_reach() {
    let rows = rows_with(
        &[
            (1, 1, Vector3::new(0.0, 300.0, 0.0), true),
            (2, 1, Vector3::new(0.0, 1500.0, 0.0), false),
            (3, 1, Vector3::new(0.0, 900.0, 0.0), false),
            (4, 1, Vector3::new(0.0, 5000.0, 0.0), false),
        ],
        0.0,
    );
    assert_eq!(pick_with(&rows, &gun(MOUNT_LIGHT, 3000.0), &free_against(&[1])), 3, "the nearest fighter, not the nearer capital");
    let rows = rows_with(&[(1, 1, Vector3::new(0.0, 300.0, 0.0), true), (4, 1, Vector3::new(0.0, 5000.0, 0.0), false)], 0.0);
    assert_eq!(pick_with(&rows, &gun(MOUNT_LIGHT, 3000.0), &free_against(&[1])), 1, "the capital when no fighter is in reach");
}

#[test]
fn a_knocked_out_mount_is_left_out_of_the_pick_and_shows_as_a_dead_point() {
    let rows = rows_with(&[(1, 1, Vector3::new(0.0, 900.0, 0.0), false)], 0.0);
    let mut m = tk::Mounts::default();
    let gun_spec = tk::Gun { range_m: 3000.0, ..tk::Gun::default() };
    for (id, kind) in [(1, MOUNT_LIGHT), (2, MOUNT_HEAVY), (3, MOUNT_INTERCEPTOR)] {
        let slot = m.add(id, 1, STATION, 0, Vector3::new(0.0, 52.0, 0.0), Vector3::new(0.0, 1.0, 0.0), 200.0, 3.0, gun_spec);
        m.kind[slot] = kind;
    }
    m.out[1] = true;
    let mut job = tk::PickJob::default();
    job.take_from(&m, &tk::Memory::default(), &table(), &tk::own_hull::Hulls::default(), &free_against(&[1]), &[STATION]);
    let slots: Vec<u32> = job.mounts.iter().map(|p| p.slot).collect();
    assert_eq!(slots, vec![0], "the knocked-out heavy and the interceptor (main thread) are not picked for");
    let mut points = Vec::new();
    mount_points(&rows, &finder(&rows), &m, &mut points);
    assert_eq!(points.iter().map(|p| (p.slot, p.alive)).collect::<Vec<_>>(), vec![(0, true), (1, false), (2, true)]);
    assert!((points[0].at - Vector3::new(0.0, 52.0, 0.0)).length() < 1e-4, "at the mount's pivot on its body");
}

#[test]
fn a_heavy_cannon_takes_capitals_first_and_fighters_when_none_is_in_reach() {
    let near_fighter = (1, 1, Vector3::new(0.0, 400.0, 0.0), false);
    let far_capital = (2, 1, Vector3::new(0.0, 5000.0, 0.0), true);
    let rows = rows_with(&[near_fighter, far_capital], 0.0);
    assert_eq!(pick_with(&rows, &gun(MOUNT_HEAVY, 6000.0), &free_against(&[1])), 2, "the capital, though further");
    let rows = rows_with(&[near_fighter, (2, 1, Vector3::new(0.0, 9000.0, 0.0), true)], 0.0);
    assert_eq!(pick_with(&rows, &gun(MOUNT_HEAVY, 6000.0), &free_against(&[1])), 1, "a fighter when no capital is in reach");
}

#[test]
fn neither_gun_picks_a_friend_a_neutral_or_the_station() {
    let rows = rows_with(
        &[(1, 0, Vector3::new(0.0, 300.0, 0.0), false), (2, 3, Vector3::new(0.0, 400.0, 0.0), false)],
        0.0,
    );
    assert_eq!(pick_with(&rows, &gun(MOUNT_LIGHT, 3000.0), &free_against(&[0, 1, 3])), 0);
    assert_eq!(pick_with(&rows, &gun(MOUNT_HEAVY, 6000.0), &free_against(&[0, 1, 3])), 0);
}

#[test]
fn a_gun_takes_a_stealthy_ship_only_with_a_lock_or_when_told() {
    let mut rows = rows_with(&[(1, 1, Vector3::new(0.0, 3500.0, 0.0), false)], 0.0);
    rows.stealth.levels = vec![0, crate::stealth::SMALL];
    rows.stealth.ranges_m = [[6000.0, 3000.0], [3000.0, 1200.0]];
    let mut m = gun(MOUNT_HEAVY, 6000.0);
    assert_eq!(pick_with(&rows, &m, &free_against(&[1])), 0, "the station sees it from 3 km");
    m.only = 1;
    assert_eq!(pick_with(&rows, &m, &free_against(&[1])), 1, "told its one target");
    m.only = 0;
    rows.positions[1] = Vector3::new(0.0, 2900.0, 0.0);
    assert_eq!(pick_with(&rows, &m, &free_against(&[1])), 1);
}

#[test]
fn the_stations_hull_hides_a_target_from_a_gun_on_its_far_side() {
    // A raider under the station is nearer, but the hull lies between it and the gun on top.
    let rows = rows_with(
        &[(1, 1, Vector3::new(0.0, -300.0, 0.0), false), (2, 1, Vector3::new(0.0, 1200.0, 0.0), false)],
        0.0,
    );
    let m = gun(MOUNT_LIGHT, 3000.0);
    assert_eq!(pick_with(&rows, &m, &free_against(&[1])), 2);
    let from = Vector3::new(0.0, 52.0 + tk::LINE_LIFT_M as f32, 0.0);
    assert!(line_blocked(&rows, &[0], 0, from, Vector3::new(0.0, -300.0, 0.0)));
    assert!(!line_blocked(&rows, &[0], 0, from, Vector3::new(0.0, 1200.0, 0.0)));
    // A gun standing inside a volume's box still fires out of it.
    let inside = Vector3::new(0.0, 49.0, 0.0);
    assert!(!line_blocked(&rows, &[0], 0, inside, Vector3::new(0.0, 1200.0, 0.0)));
}

#[test]
fn the_latch_sets_once_per_side_and_holds_again() {
    let mut latch = Latch::default();
    assert!(latch.set(0, 1));
    assert!(!latch.set(0, 1));
    assert!(latch.set(0, 2));
    assert!(latch.is_free(0, 1) && latch.free_any(0) && !latch.free_any(1));
    latch.hold(0, Some(1));
    assert!(!latch.is_free(0, 1) && latch.is_free(0, 2));
    latch.hold(0, None);
    assert!(!latch.free_any(0));
}

#[test]
fn the_sides_a_people_is_free_against_stay_while_one_stations_grid_is_off() {
    let mut latch = Latch::default();
    latch.set(0, 1);
    latch.set(2, 1);
    latch.set(0, 3);
    assert_eq!(latch.sides_free(0), vec![1, 3]);
    assert!(latch.sides_free(1).is_empty());
    latch.set_off(0, true);
    assert_eq!(latch.sides_free(0), vec![1, 3], "their other stations fight on");
}

#[test]
fn a_hit_frees_the_grid_on_the_station_or_a_friend_near_a_gun_only() {
    let rows = rows_with(
        &[
            (1, 1, Vector3::new(0.0, 900.0, 0.0), false),
            (2, 0, Vector3::new(0.0, 700.0, 0.0), false),
            (3, 0, Vector3::new(0.0, 40_000.0, 0.0), false),
            (4, 3, Vector3::new(0.0, 600.0, 0.0), false),
        ],
        0.0,
    );
    let rel = table();
    let near = |p: Vector3| f64::from(p.length()) <= 3000.0;
    assert!(hit_frees(&rows, 0, 1, 0, &rel, near), "the station hit by a raider");
    assert!(hit_frees(&rows, 2, 1, 0, &rel, near), "a friend near a gun");
    assert!(!hit_frees(&rows, 3, 1, 0, &rel, near), "a friend far off");
    assert!(!hit_frees(&rows, 4, 1, 0, &rel, near), "a neutral is no friend");
    assert!(!hit_frees(&rows, 0, 3, 0, &rel, near), "a neutral's shot does not free it");
}

// Bolts by `(kind, faction, at, velocity)`, each living 5 s.
fn bolts_of(list: &[(u8, u32, Vector3, Vector3)]) -> Bolts {
    let mut b = Bolts::default();
    for (k, &(kind, faction, at, v)) in list.iter().enumerate() {
        b.ids.push(-(k as i64) - 1);
        b.positions.push(at);
        b.velocities.push(v);
        b.last_steps.push(Vector3::ZERO);
        b.faction_ix.push(faction);
        b.shooters.push(1);
        b.kinds.push(kind);
        b.radii.push(0.3);
        b.damage.push(6.0);
        b.expires_at.push(5.0);
        b.spent.push(false);
    }
    b
}

#[test]
fn an_interceptor_sees_only_hostile_shots_whose_path_meets_the_hull() {
    let rows = rows_with(&[], 0.0);
    let down = Vector3::new(0.0, -350.0, 0.0);
    let bolts = bolts_of(&[
        (KIND_BOLT, 1, Vector3::new(0.0, 800.0, 0.0), down),                     // at the hull
        (KIND_BOLT, 1, Vector3::new(0.0, 800.0, 0.0), Vector3::new(0.0, 350.0, 0.0)), // away
        (KIND_BEAM, 1, Vector3::new(0.0, 800.0, 0.0), down),                     // a beam: never
        (KIND_BOLT, 0, Vector3::new(0.0, 800.0, 0.0), down),                     // friendly
        (KIND_BOLT, 3, Vector3::new(0.0, 800.0, 0.0), down),                     // neutral
        (KIND_BOLT, 1, Vector3::new(0.0, 2800.0, 0.0), down),                    // out of reach
        (KIND_MISSILE, 2, Vector3::new(20.0, 900.0, 0.0), down),                 // a missile at the hull
    ]);
    let mut out = Vec::new();
    let pivot = Vector3::new(0.0, 52.0, 0.0);
    let mut times = vec![NOT_SWEPT; bolts.ids.len()];
    incoming(&rows, &[0], &bolts, 0, &table(), pivot, 1500.0, 0.0, &mut times, &mut out);
    let seen: Vec<u32> = out.iter().map(|c| c.bolt).collect();
    assert_eq!(seen, vec![0, 6]);
    assert!((out[0].hit_in_s - 750.0 / 350.0).abs() < 1e-3, "it meets the roof at y 50 ({})", out[0].hit_in_s);
    assert!(out[1].missile);
}

#[test]
fn the_batteries_sweep_each_bolt_against_the_hull_once_a_tick() {
    let rows = rows_with(&[], 0.0);
    let down = Vector3::new(0.0, -350.0, 0.0);
    let bolts = bolts_of(&[
        (KIND_BOLT, 1, Vector3::new(0.0, 800.0, 0.0), down),
        (KIND_BOLT, 0, Vector3::new(0.0, 800.0, 0.0), down), // friendly: never swept
        (KIND_BOLT, 1, Vector3::new(0.0, 800.0, 0.0), Vector3::new(0.0, 350.0, 0.0)), // away: swept, no hit
    ]);
    let mut times = vec![NOT_SWEPT; bolts.ids.len()];
    let (mut first, mut second) = (Vec::new(), Vec::new());
    let (top, side) = (Vector3::new(0.0, 52.0, 0.0), Vector3::new(52.0, 0.0, 0.0));
    incoming(&rows, &[0], &bolts, 0, &table(), top, 1500.0, 0.0, &mut times, &mut first);
    assert_eq!(times[0], time_to_hull(&rows, &[0], &bolts, 0, 0.0).unwrap(), "kept as swept");
    assert!(times[1].is_nan() && times[2] == f64::INFINITY, "{times:?}");
    // A second battery reads the kept times: the same list as a fresh sweep gives.
    incoming(&rows, &[0], &bolts, 0, &table(), side, 1500.0, 0.0, &mut times, &mut second);
    let mut fresh = Vec::new();
    incoming(&rows, &[0], &bolts, 0, &table(), side, 1500.0, 0.0, &mut vec![NOT_SWEPT; 3], &mut fresh);
    assert_eq!(second, fresh);
    assert_eq!(first, second);
}

#[test]
fn a_battery_takes_only_a_projectile_inside_its_arc_that_the_hull_does_not_hide() {
    // A battery near the roof's edge, base up, its arc down to 10 degrees below the base.
    let rows = rows_with(&[], 0.0);
    let f = tk::frame(&Basis::IDENTITY, Vector3::ZERO, Vector3::new(48.0, 52.0, 0.0), Vector3::UP, Vector3::BACK);
    let low = (-10_f64).to_radians();
    let bolts = bolts_of(&[
        // Under the station, rising into its floor: the soonest to hit, but the hull lies between.
        (KIND_BOLT, 1, Vector3::new(0.0, -300.0, 0.0), Vector3::new(0.0, 350.0, 0.0)),
        // Off the flank, 19 degrees below the base, climbing into the side: a clear line but out of the arc.
        (KIND_BOLT, 1, Vector3::new(500.0, -100.0, 0.0), Vector3::new(-315.0, 70.0, 0.0)),
        // Above, falling on the roof: in reach.
        (KIND_BOLT, 1, Vector3::new(0.0, 800.0, 0.0), Vector3::new(0.0, -350.0, 0.0)),
    ]);
    let mut times = vec![NOT_SWEPT; bolts.ids.len()];
    let mut list = Vec::new();
    incoming(&rows, &[0], &bolts, 0, &table(), f.pivot, 1500.0, 0.0, &mut times, &mut list);
    assert_eq!(list.iter().map(|c| c.bolt).collect::<Vec<_>>(), vec![0, 1, 2], "all three come at the hull");
    assert!(list[0].hit_in_s < list[1].hit_in_s && list[1].hit_in_s < list[2].hit_in_s, "{list:?}");
    let from = tk::own_hull::line_start(&f);
    assert!(line_blocked(&rows, &[0], 0, from, bolts.positions[0]));
    assert!(!line_blocked(&rows, &[0], 0, from, bolts.positions[1]));
    assert_eq!(choose(&list, &[false; 3]).unwrap().bolt, 0, "unfiltered, the soonest");
    let pick = |taken: &[bool]| choose_in_reach(&rows, &[0], &bolts, &f, low, &list, taken).map(|c| c.bolt);
    assert_eq!(pick(&[false; 3]), Some(2), "the one above, past the hidden and the low");
    assert_eq!(pick(&[false, false, true]), None, "the other two it cannot shoot");
    assert_eq!(choose_in_reach(&rows, &[0], &bolts, &f, -FRAC_PI_2, &list, &[false, false, true]).map(|c| c.bolt), Some(1), "a full arc reaches the low one");
}

#[test]
fn an_interceptor_takes_a_missile_first_then_the_bolt_that_hits_soonest() {
    let c = |bolt: u32, missile: bool, hit_in_s: f64| Incoming { bolt, missile, hit_in_s };
    let list = [c(0, false, 0.5), c(1, false, 0.2), c(2, true, 3.0), c(3, true, 1.0)];
    assert_eq!(choose(&list, &[false; 4]).unwrap().bolt, 3, "the missile that hits soonest");
    assert_eq!(choose(&list, &[false, false, false, true]).unwrap().bolt, 2, "another battery took that one");
    assert_eq!(choose(&list, &[false, false, true, true]).unwrap().bolt, 1, "then the bolt that hits soonest");
    assert_eq!(choose(&list, &[true; 4]), None);
}

#[test]
fn a_beam_is_never_interceptable() {
    let bolts = bolts_of(&[(KIND_BEAM, 1, Vector3::ZERO, Vector3::ZERO), (KIND_BOLT, 1, Vector3::ZERO, Vector3::ZERO)]);
    assert!(!interceptable(&bolts, 0, 0, &table()));
    assert!(interceptable(&bolts, 1, 0, &table()));
}

#[test]
fn a_drum_guns_shot_carries_the_skin_speed_under_it() {
    let rows = rows_with(&[], 0.148);
    let v = mount_velocity(&rows, 0, Vector3::new(300.0, 0.0, 0.0));
    assert!((v.y - 0.148 * 300.0).abs() < 1e-3 && v.x.abs() < 1e-3, "{v:?}");
    let still = rows_with(&[], 0.0);
    assert_eq!(mount_velocity(&still, 0, Vector3::new(300.0, 0.0, 0.0)), Vector3::ZERO);
}

#[test]
fn a_capital_is_a_capital_kind_or_a_hull_bigger_than_a_fighter() {
    let rows = rows_with(&[(1, 1, Vector3::ZERO, true), (2, 1, Vector3::ZERO, false)], 0.0);
    assert!(is_capital(&rows, 1) && !is_capital(&rows, 2));
}

// --- M7-T41: the batteries' pulses ---------------------------------------------------------------------------------

// Bolts by `(kind, faction, at, last step, radius)`: where each is now and how it moved in the last tick.
fn moving_bolts(list: &[(u8, u32, Vector3, Vector3, f64)]) -> Bolts {
    let mut b = bolts_of(&list.iter().map(|&(k, f, at, step, _)| (k, f, at, scale(step, 60.0))).collect::<Vec<_>>());
    for (i, &(_, _, _, step, r)) in list.iter().enumerate() {
        b.last_steps[i] = step;
        b.radii[i] = r;
    }
    b
}

#[test]
fn two_spheres_touch_at_the_first_moment_they_come_within_reach() {
    let v = |x: f32, y: f32, z: f32| Vector3::new(x, y, z);
    // Head on, 40 m apart, each moving 30 m: they meet a third of the way (reach 2 m: 38 m closed of 60).
    let t = first_touch(v(0.0, 0.0, 0.0), v(30.0, 0.0, 0.0), v(40.0, 0.0, 0.0), v(-30.0, 0.0, 0.0), 2.0).unwrap();
    assert!((t - 38.0 / 60.0).abs() < 1e-9, "{t}");
    assert_eq!(first_touch(v(0.0, 0.0, 0.0), v(10.0, 0.0, 0.0), v(0.0, 1.0, 0.0), v(10.0, 0.0, 0.0), 2.0), Some(0.0), "already touching");
    assert_eq!(first_touch(v(0.0, 0.0, 0.0), v(30.0, 0.0, 0.0), v(40.0, 5.0, 0.0), v(-30.0, 0.0, 0.0), 2.0), None, "they pass 5 m apart");
    assert_eq!(first_touch(v(0.0, 0.0, 0.0), v(10.0, 0.0, 0.0), v(40.0, 0.0, 0.0), v(-10.0, 0.0, 0.0), 2.0), None, "not yet this tick");
    assert_eq!(first_touch(v(0.0, 0.0, 0.0), v(-10.0, 0.0, 0.0), v(40.0, 0.0, 0.0), v(10.0, 0.0, 0.0), 2.0), None, "moving apart");
}

#[test]
fn a_battery_fires_its_barrels_in_turn_each_after_its_recharge() {
    let m = [Vector3::new(-2.2, 1.4, -9.0), Vector3::new(2.2, 1.4, -9.0), Vector3::new(2.2, -1.4, -9.0), Vector3::new(-2.2, -1.4, -9.0)];
    let mut b = Battery::with(Vector3::ZERO, &m, 1.0);
    let mut fired = Vec::new();
    // The battery's own 0.25 s interval offers a shot every quarter second; a barrel fires only once recharged.
    for k in 0..12 {
        let now = 0.25 * f64::from(k);
        if b.barrel_ready(now) {
            fired.push((k, b.fire(now)));
        }
    }
    assert_eq!(fired.iter().map(|f| f.1).collect::<Vec<_>>(), vec![0, 1, 2, 3, 0, 1, 2, 3, 0, 1, 2, 3], "four shots a second, in turn");
    let mut slow = Battery::with(Vector3::ZERO, &m, 2.0);
    let shots = (0..12).filter(|&k| {
        let now = 0.25 * f64::from(k);
        slow.barrel_ready(now) && {
            slow.fire(now);
            true
        }
    });
    assert_eq!(shots.count(), 8, "a 2 s recharge leaves the fifth quarter-second waiting for its barrel");
    let one = Battery::single(5.4, 1.0);
    assert_eq!((one.count, one.muzzles[0]), (1, Vector3::new(0.0, 0.0, -5.4)), "no model data: one barrel down the axis");
}

#[test]
fn a_muzzle_turns_with_the_yaw_and_the_pitch_as_the_mounts_nodes_do() {
    let up = Vector3::UP;
    let f = tk::frame(&Basis::IDENTITY, Vector3::new(10.0, 0.0, 0.0), Vector3::ZERO, up, Vector3::FORWARD);
    let m = Vector3::new(2.2, 1.4, -9.0);
    let near = |a: Vector3, b: Vector3| f64::from(dist_sq(a, b)) < 1e-6;
    assert!(near(muzzle_point(&f, 0.0, 0.0, Vector3::ZERO, m), Vector3::new(12.2, 1.4, -9.0)), "at rest: as placed");
    assert!(near(muzzle_point(&f, FRAC_PI_2, 0.0, Vector3::ZERO, m), Vector3::new(1.0, 1.4, -2.2)), "a quarter turn left");
    assert!(near(muzzle_point(&f, 0.0, FRAC_PI_2, Vector3::ZERO, m), Vector3::new(12.2, 9.0, 1.4)), "straight up");
    assert!(
        near(muzzle_point(&f, 0.0, 0.0, Vector3::new(0.0, 3.0, 0.0), Vector3::ZERO), Vector3::new(10.0, 3.0, 0.0)),
        "the trunnion over the base"
    );
    // The barrel's line runs from the trunnion along the core's own aim direction.
    let (az, el) = (0.7, 0.4);
    let tip = muzzle_point(&f, az, el, Vector3::ZERO, Vector3::new(0.0, 0.0, -9.0));
    assert!(near(tip, add(f.pivot, scale(tk::direction_of(&f, az, el), 9.0))), "the muzzle lies down the aimed barrel");
}

#[test]
fn a_pulse_takes_the_first_hostile_projectile_it_meets_and_only_that() {
    let v = |x: f32, y: f32, z: f32| Vector3::new(x, y, z);
    // Row 0 a pulse of the station (faction 0) that moved 33 m along +x; rows 1-5 projectiles near its path.
    let bolts = moving_bolts(&[
        (KIND_INTERCEPT, 0, v(33.0, 0.0, 0.0), v(33.0, 0.0, 0.0), 2.5),
        (KIND_BOLT, 0, v(10.0, 0.0, 0.0), v(-16.0, 0.0, 0.0), 0.3), // a friend's bolt across its path
        (KIND_BEAM, 1, v(12.0, 0.0, 0.0), v(-16.0, 0.0, 0.0), 0.5), // a beam: never
        (KIND_BOLT, 1, v(20.0, 0.0, 0.0), v(-16.0, 0.0, 0.0), 0.3), // hostile, met second
        (KIND_MISSILE, 1, v(14.0, 1.0, 0.0), v(-5.0, 0.0, 0.0), 2.0), // hostile, met first
        (KIND_BOLT, 1, v(20.0, 30.0, 0.0), v(-16.0, 0.0, 0.0), 0.3), // hostile, 30 m off: missed
    ]);
    let mut scratch = PulseScratch::default();
    let mut hits = Vec::new();
    pulse_hits(&bolts, &table(), &mut scratch, &mut hits);
    assert_eq!(hits.len(), 1, "{hits:?}");
    assert_eq!((hits[0].pulse, hits[0].target), (0, 4), "the missile it reached first");
    // A second pulse on the same path the same tick takes the next one; a spent pulse takes nothing.
    let mut two = moving_bolts(&[
        (KIND_INTERCEPT, 0, v(33.0, 0.0, 0.0), v(33.0, 0.0, 0.0), 2.5),
        (KIND_INTERCEPT, 0, v(33.0, 0.5, 0.0), v(33.0, 0.0, 0.0), 2.5),
        (KIND_BOLT, 1, v(20.0, 0.0, 0.0), v(-16.0, 0.0, 0.0), 0.3),
        (KIND_MISSILE, 1, v(14.0, 1.0, 0.0), v(-5.0, 0.0, 0.0), 2.0),
    ]);
    pulse_hits(&two, &table(), &mut scratch, &mut hits);
    assert_eq!(hits.iter().map(|h| (h.pulse, h.target)).collect::<Vec<_>>(), vec![(0, 3), (1, 2)], "one projectile, one pulse");
    two.spent[0] = true;
    pulse_hits(&two, &table(), &mut scratch, &mut hits);
    assert_eq!(hits.iter().map(|h| (h.pulse, h.target)).collect::<Vec<_>>(), vec![(1, 3)], "a spent pulse is gone");
    // No pulse in flight: nothing to do.
    let none = moving_bolts(&[(KIND_BOLT, 1, v(0.0, 0.0, 0.0), v(1.0, 0.0, 0.0), 0.3)]);
    pulse_hits(&none, &table(), &mut scratch, &mut hits);
    assert!(hits.is_empty());
}

#[test]
fn a_pulse_does_not_meet_another_pulse_or_its_own_side() {
    let v = |x: f32, y: f32, z: f32| Vector3::new(x, y, z);
    // A raider-side pulse (faction 1) crossing the station's pulse and the station's own missile: pulses are never targets,
    // and the station's pulse leaves its own side's missile alone, which the raiders' pulse takes.
    let bolts = moving_bolts(&[
        (KIND_INTERCEPT, 0, v(33.0, 0.0, 0.0), v(33.0, 0.0, 0.0), 2.5),
        (KIND_INTERCEPT, 1, v(10.0, 0.0, 0.0), v(-20.0, 0.0, 0.0), 2.5),
        (KIND_MISSILE, 0, v(15.0, 0.0, 0.0), v(-5.0, 0.0, 0.0), 2.0),
    ]);
    let mut scratch = PulseScratch::default();
    let mut hits = Vec::new();
    pulse_hits(&bolts, &table(), &mut scratch, &mut hits);
    assert_eq!(hits.iter().map(|h| (h.pulse, h.target)).collect::<Vec<_>>(), vec![(1, 2)], "{hits:?}");
}

#[test]
fn a_battery_shows_its_barrels_along_the_pulse_it_fires() {
    let f = tk::frame(&Basis::IDENTITY, Vector3::ZERO, Vector3::ZERO, Vector3::UP, Vector3::FORWARD);
    let trunnion = Vector3::new(0.0, 2.0, 0.0);
    let corner = Vector3::new(2.2, 1.4, -4.0);
    let (speed, life) = (1500.0, 2.0);
    let min_el = (-10_f64).to_radians();
    // A bolt 20 m off and crossing: up close a corner muzzle's own lead differs from the trunnion's by degrees.
    let target = Vector3::new(-6.0, 9.0, -18.0);
    let velocity = Vector3::new(60.0, 0.0, 20.0);
    let lead = |from: Vector3| {
        let l = crate::brain_maths::solve(from, Vector3::ZERO, target, velocity, speed, life);
        l.ok.then_some((l.aim_dir, l.t))
    };
    let at = muzzle_point(&f, 0.0, 0.0, trunnion, Vector3::ZERO);
    let from_trunnion = lead(at).expect("the trunnion leads it");
    let barrel = Barrel {
        min_elevation: min_el,
        azimuth: 0.0,
        trunnion,
        muzzle: corner,
    };
    let s = battery_shot(&f, &barrel, speed, from_trunnion, lead);
    let angle = |a: Vector3, b: Vector3| f64::from(length(sub(a, b))).to_degrees();
    let shown = tk::direction_of(&f, s.azimuth, s.elevation);
    assert!(angle(shown, s.aim) < 0.01, "the barrels point down the pulse's line: {:.3} degrees off", angle(shown, s.aim));
    let laid = tk::angles_of(&f, from_trunnion.0);
    let old = tk::direction_of(&f, laid.0, laid.1);
    assert!(angle(old, s.aim) > 1.0, "laid on the trunnion's lead they were {:.2} degrees off", angle(old, s.aim));
    // M8-T10: the pulse starts at the tip of the barrel as shown, not where the trunnion's lead would have put the muzzle.
    let drawn = muzzle_point(&f, s.azimuth, s.elevation, trunnion, corner);
    assert!(f64::from(dist_sq(s.muzzle, drawn)) < 1e-9, "the pulse leaves the drawn barrel's tip");
    let old_muzzle = muzzle_point(&f, laid.0, laid.1, trunnion, corner);
    assert!(f64::from(dist_sq(s.muzzle, old_muzzle)).sqrt() > 0.1, "laid on the trunnion's lead the tip was elsewhere");
}

// The interceptor battery model's trunnion and four muzzles (`grid_interceptor_battery`'s pitch frame), m.
const MODEL_TRUNNION: Vector3 = Vector3::new(0.0, 12.5, 0.0);
const MODEL_MUZZLES: [Vector3; 4] = [
    Vector3::new(3.9, 1.4, -8.4),
    Vector3::new(-3.9, -1.4, -8.4),
    Vector3::new(-3.9, 1.4, -8.4),
    Vector3::new(3.9, -1.4, -8.4),
];
const MODEL_MIN_ELEVATION: f64 = -0.174_532_925;

fn model_frame() -> tk::Frame {
    tk::frame(&Basis::IDENTITY, Vector3::new(40.0, -7.0, 15.0), Vector3::ZERO, Vector3::UP, Vector3::FORWARD)
}

fn model_barrel(k: usize, azimuth: f64) -> Barrel {
    Barrel {
        min_elevation: MODEL_MIN_ELEVATION,
        azimuth,
        trunnion: MODEL_TRUNNION,
        muzzle: MODEL_MUZZLES[k],
    }
}

// How far `point` lies from the line a barrel laid at the angles fires down.
fn off_the_barrels_line(b: &Barrel, (az, el): (f64, f64), point: Vector3) -> f64 {
    let f = model_frame();
    let to = sub(point, muzzle_point(&f, az, el, b.trunnion, b.muzzle));
    let down = tk::direction_of(&f, az, el);
    f64::from(length(sub(to, scale(down, dot(to, down)))))
}

// What a shot of the model's battery at a projectile shows: the shot, how far its line passes from where the lead says they
// meet, how far the pulse starts from the drawn barrel's tip, how far the muzzle laid on the trunnion's lead (before M8-T10)
// was from that tip, and the angle between the drawn barrel and the pulse, degrees.
fn model_shot(b: &Barrel, target: Vector3, velocity: Vector3) -> (BatteryShot, f64, f64, f64, f64) {
    let f = model_frame();
    let lead = |from: Vector3| {
        let l = crate::brain_maths::solve(from, Vector3::ZERO, target, velocity, 2000.0, 1.0);
        l.ok.then_some((l.aim_dir, l.t))
    };
    let from_trunnion = lead(muzzle_point(&f, 0.0, 0.0, b.trunnion, Vector3::ZERO)).expect("the trunnion leads it");
    let s = battery_shot(&f, b, 2000.0, from_trunnion, lead);
    let to_meet = sub(add(target, scale(velocity, s.flight_s as f32)), s.muzzle);
    let off_line = f64::from(length(sub(to_meet, scale(s.aim, dot(to_meet, s.aim)))));
    let drawn = muzzle_point(&f, s.azimuth, s.elevation, b.trunnion, b.muzzle);
    let laid = tk::angles_of(&f, from_trunnion.0);
    let before = muzzle_point(&f, laid.0, laid.1.clamp(b.min_elevation, FRAC_PI_2), b.trunnion, b.muzzle);
    let from_tip = f64::from(dist_sq(s.muzzle, drawn)).sqrt();
    let askew = f64::from(length(sub(tk::direction_of(&f, s.azimuth, s.elevation), s.aim))).to_degrees();
    (s, off_line, from_tip, f64::from(dist_sq(before, drawn)).sqrt(), askew)
}

#[test]
fn a_barrel_is_laid_so_its_line_passes_through_the_point() {
    let f = model_frame();
    let trunnion = add(f.pivot, MODEL_TRUNNION);
    for (k, _) in MODEL_MUZZLES.iter().enumerate() {
        let b = model_barrel(k, 0.3);
        for way in [Vector3::new(0.55, 0.45, -0.7), Vector3::new(-0.8, 0.1, 0.6), Vector3::new(0.2, 0.9, 0.3)] {
            for range in [12.0_f32, 30.0, 400.0, 1500.0] {
                let point = add(trunnion, scale(normalized(way), range));
                let off = off_the_barrels_line(&b, lay_on(&f, &b, point), point);
                assert!(off < 2e-3, "barrel {k}, {range} m toward {way:?}: its line passes {off:.4} m from the point");
            }
        }
    }
    // A barrel on the mount's axis is laid as the trunnion's own line.
    let plain = Barrel {
        min_elevation: MODEL_MIN_ELEVATION,
        azimuth: 0.0,
        trunnion: Vector3::ZERO,
        muzzle: Vector3::new(0.0, 0.0, -5.4),
    };
    let way = normalized(Vector3::new(-0.3, 0.5, -0.6));
    let (az, el) = lay_on(&f, &plain, add(f.pivot, scale(way, 80.0)));
    let (want_az, want_el) = tk::angles_of(&f, way);
    assert!((az - want_az).abs() < 1e-6 && (el - want_el).abs() < 1e-6, "one barrel down the axis: the line's own angles");
}

#[test]
fn a_mount_keeps_its_azimuth_for_a_point_no_turn_brings_its_barrel_onto() {
    let f = model_frame();
    let b = model_barrel(0, 0.7);
    // Right over the mount, and 2 m off its axis: nearer the axis than the barrel's 3.9 m beside it.
    for aside in [0.0_f32, 2.0] {
        let point = add(f.pivot, Vector3::new(aside, 900.0, 0.0));
        let (az, el) = lay_on(&f, &b, point);
        assert_eq!(az, 0.7, "{aside} m off the axis: the azimuth as it was");
        assert!(el > 1.5 && el <= FRAC_PI_2, "{aside} m off the axis: lifted to the point, {el:.3} rad");
    }
    // Just outside that reach the barrel turns onto it again.
    let point = add(f.pivot, Vector3::new(4.5, 900.0, 0.0));
    assert!(off_the_barrels_line(&b, lay_on(&f, &b, point), point) < 2e-3, "4.5 m off the axis: on the barrel's line");
    // Under the arc the barrels stop at its floor.
    let low = add(add(f.pivot, MODEL_TRUNNION), Vector3::new(0.0, -20.0, -40.0));
    assert_eq!(lay_on(&f, &b, low).1, MODEL_MIN_ELEVATION, "the elevation stays inside the arc");
}

#[test]
fn a_pulse_leaves_the_drawn_barrel_tip_at_30_m_and_at_long_range() {
    let trunnion = add(model_frame().pivot, MODEL_TRUNNION);
    let velocity = Vector3::new(120.0, -40.0, 300.0);
    let mut worst_before: f64 = 0.0;
    // A crossing bolt 30 m and 1.4 km from the trunnion, up and to a side of the rest line, for each barrel in turn.
    for range in [30.0_f32, 1400.0] {
        for k in 0..MODEL_MUZZLES.len() {
            let target = add(trunnion, scale(normalized(Vector3::new(0.55, 0.45, -0.7)), range));
            let (_, off_line, from_tip, before, askew) = model_shot(&model_barrel(k, 0.0), target, velocity);
            assert!(from_tip < 1e-3, "barrel {k} at {range} m: the pulse starts {from_tip:.4} m from the drawn tip");
            assert!(off_line < 0.02, "barrel {k} at {range} m: its line passes {off_line:.4} m from the meeting");
            assert!(askew < 0.01, "barrel {k} at {range} m: the barrel lies {askew:.4} degrees off the pulse");
            if range < 100.0 {
                worst_before = worst_before.max(before);
            }
        }
    }
    assert!(worst_before > 1.0, "laid on the trunnion's lead, a 30 m shot started {worst_before:.2} m off the drawn tip");
}

#[test]
fn a_pulse_at_a_target_right_overhead_still_leaves_the_drawn_tip_on_its_own_lead() {
    // A bolt falling down the mount's axis: no turn brings a barrel 3.9 m beside the axis onto it, so the mount holds its
    // azimuth; the pulse still starts at the drawn tip and flies its lead, a fraction of a degree off the barrel at 900 m.
    let f = model_frame();
    for k in 0..MODEL_MUZZLES.len() {
        let target = add(f.pivot, Vector3::new(0.0, 900.0, 0.0));
        let (s, off_line, from_tip, _, askew) = model_shot(&model_barrel(k, 0.4), target, Vector3::new(0.0, -350.0, 0.0));
        assert_eq!(s.azimuth, 0.4, "barrel {k}: the mount does not spin under a target overhead");
        assert!(from_tip < 1e-3, "barrel {k}: the pulse starts {from_tip:.4} m from the drawn tip");
        assert!(off_line < 0.02, "barrel {k}: its line passes {off_line:.4} m from the meeting");
        assert!(askew < 0.5, "barrel {k}: the barrel lies {askew:.3} degrees off the pulse");
    }
}

#[test]
fn a_pulse_below_the_arc_still_leaves_the_drawn_barrel_tip() {
    // A bolt 25 m off and 20 degrees under the base: the barrels stop at the arc's edge and the pulse starts at their tip.
    let trunnion = add(model_frame().pivot, MODEL_TRUNNION);
    let low = (-20_f32).to_radians();
    let target = add(trunnion, scale(Vector3::new(0.0, low.sin(), -low.cos()), 25.0));
    let (s, off_line, from_tip, _, _) = model_shot(&model_barrel(0, 0.0), target, Vector3::new(30.0, 0.0, 0.0));
    assert_eq!(s.elevation, MODEL_MIN_ELEVATION, "the barrels stay inside the arc");
    assert!(from_tip < 1e-3, "the pulse starts {from_tip:.4} m from the drawn tip");
    assert!(off_line < 0.02, "its line passes {off_line:.4} m from the meeting");
}

#[test]
fn a_battery_with_no_lead_from_its_muzzle_keeps_the_trunnions_lead() {
    let f = model_frame();
    let b = model_barrel(2, 0.0);
    let aim = normalized(Vector3::new(0.3, 0.4, -0.8));
    let s = battery_shot(&f, &b, 2000.0, (aim, 0.5), |_| None);
    assert_eq!((s.aim, s.flight_s), (aim, 0.5), "the trunnion's lead as given");
    let drawn = muzzle_point(&f, s.azimuth, s.elevation, b.trunnion, b.muzzle);
    assert!(f64::from(dist_sq(s.muzzle, drawn)) < 1e-12, "from the drawn barrel's tip all the same");
}

#[test]
fn a_grid_switched_off_picks_nothing_and_on_again_picks_as_before() {
    // M8-T34: the station's "defense grid off".
    let rows = rows_with(&[(1, 1, Vector3::new(0.0, 900.0, 0.0), false)], 0.0);
    let mut latch = free_against(&[1]);
    assert!(latch.set_off(0, true));
    assert!(!latch.set_off(0, true), "already off");
    assert_eq!(pick_with(&rows, &gun(MOUNT_LIGHT, 3000.0), &latch), 0, "off: the light gun holds");
    assert_eq!(pick_with(&rows, &gun(MOUNT_HEAVY, 3000.0), &latch), 0, "and the heavy cannon");
    latch.set_cover(0, 1, 2000.0);
    assert_eq!(pick_with(&rows, &gun(MOUNT_LIGHT, 3000.0), &latch), 0, "covering fire does not override off");
    assert!(latch.set_off(0, false));
    assert_eq!(pick_with(&rows, &gun(MOUNT_LIGHT, 3000.0), &latch), 1, "on again");
}

#[test]
fn covering_fire_takes_hostiles_near_the_covered_ship_first_latched_or_not() {
    // M8-T34 (maintainer): body 10 is the player's ship, an ally of the grid; covering fire round it within 2 km.
    let rows = rows_with(
        &[
            (10, 0, Vector3::new(0.0, 2500.0, 0.0), false),
            (1, 1, Vector3::new(0.0, 600.0, 0.0), false),   // nearest the gun, far from the player
            (2, 1, Vector3::new(500.0, 2500.0, 0.0), false), // 500 m from the player
            (3, 1, Vector3::new(0.0, 3500.0, 0.0), false),   // 1 km from the player, farther still from the gun
        ],
        0.0,
    );
    let mut latch = Latch::default();
    assert_eq!(pick_with(&rows, &gun(MOUNT_LIGHT, 3000.0), &latch), 0, "never first, without covering fire");
    latch.set_cover(0, 10, 2000.0);
    assert_eq!(latch.cover_of(0).map(|c| c.body), Some(10));
    assert_eq!(pick_with(&rows, &gun(MOUNT_LIGHT, 3000.0), &latch), 2, "the hostile nearest the player, not the gun");
    assert_eq!(pick_with(&rows, &gun(MOUNT_HEAVY, 3000.0), &latch), 2, "every gun that reaches, whatever its class");
    latch.set(0, 1);
    assert_eq!(pick_with(&rows, &gun(MOUNT_LIGHT, 3000.0), &latch), 2, "latched too: the player's neighbourhood still first");
    latch.set_cover(0, 10, 300.0);
    assert_eq!(pick_with(&rows, &gun(MOUNT_LIGHT, 3000.0), &latch), 1, "none inside the radius: the usual pick");
    latch.set_cover(0, 0, 2000.0);
    assert_eq!(latch.cover_of(0), None, "body 0 ends it");
    let unlatched = Latch { cover: vec![Cover { grid: 0, body: 10, radius_m: 300.0 }], ..Latch::default() };
    assert_eq!(pick_with(&rows, &gun(MOUNT_LIGHT, 3000.0), &unlatched), 0, "outside the radius an unlatched side is held");
    let gone = Latch { cover: vec![Cover { grid: 0, body: 99, radius_m: 2000.0 }], ..Latch::default() };
    assert_eq!(pick_with(&rows, &gun(MOUNT_LIGHT, 3000.0), &gone), 0, "a covered ship no longer in play covers nothing");
}

#[test]
fn a_rapid_fire_gun_takes_fighters_first_as_a_light_turret_does() {
    let rows = rows_with(
        &[
            (1, 1, Vector3::new(0.0, 300.0, 0.0), true),
            (2, 1, Vector3::new(0.0, 1500.0, 0.0), false),
            (3, 1, Vector3::new(0.0, 900.0, 0.0), false),
        ],
        0.0,
    );
    assert_eq!(pick_with(&rows, &gun(MOUNT_RAPID, 3000.0), &free_against(&[1])), 3, "the nearest fighter, not the nearer capital");
    assert_eq!(pick_with(&rows, &gun(MOUNT_RAPID, 3000.0), &Latch::default()), 0, "never first");
}

#[test]
fn a_gun_that_turns_only_so_far_takes_what_it_can_lay_on_first() {
    // Two fighters over the mount: the nearer one behind its rest direction, the farther one ahead of it.
    let rows = rows_with(
        &[(1, 1, Vector3::new(0.0, 252.0, 600.0), false), (2, 1, Vector3::new(0.0, 252.0, -1500.0), false)],
        0.0,
    );
    let mut limited = gun(MOUNT_LIGHT, 3000.0);
    assert_eq!(pick_with(&rows, &limited, &free_against(&[1])), 1, "all round: the nearer");
    limited.limits = Some(tk::rig::Limits {
        forward: Vector3::new(0.0, 0.0, -1.0),
        traverse: 100_f64.to_radians(),
        max_elevation: 60_f64.to_radians(),
    });
    assert_eq!(pick_with(&rows, &limited, &free_against(&[1])), 2, "the one inside its traverse");
    let behind = rows_with(&[(1, 1, Vector3::new(0.0, 252.0, 600.0), false)], 0.0);
    assert_eq!(pick_with(&behind, &limited, &free_against(&[1])), 1, "one outside it only when nothing else is there");
}

#[test]
fn the_guns_leave_an_enemys_ship_without_a_gun_alone_unless_told() {
    let unarmed = (1, 1, Vector3::new(0.0, 400.0, 0.0), false);
    let armed = (2, 1, Vector3::new(0.0, 900.0, 0.0), false);
    let mut rows = rows_with(&[unarmed, armed, (10, 0, Vector3::new(0.0, 500.0, 0.0), false)], 0.0);
    let free = free_against(&[1]);
    assert_eq!(pick_with(&rows, &gun(MOUNT_LIGHT, 3000.0), &free), 1, "with a gun it is a target like any other");
    rows.prey.harmless = Arc::new([1].into());
    let mut covering = Latch::default();
    covering.set_cover(0, 10, 2000.0);
    for kind in [MOUNT_LIGHT, MOUNT_HEAVY, MOUNT_RAPID] {
        assert_eq!(pick_with(&rows, &gun(kind, 3000.0), &free), 2, "the one behind it");
        assert_eq!(pick_with(&rows, &gun(kind, 3000.0), &covering), 2, "under covering fire too");
        let told = PickMount { only: 1, ..gun(kind, 3000.0) };
        assert_eq!(pick_with(&rows, &told, &free), 1, "told, it fires at it");
    }
    rows.faction_ix[2] = 0;
    assert_eq!(pick_with(&rows, &gun(MOUNT_LIGHT, 3000.0), &free), 0, "nobody else: it holds");
    rows.prey.hunters = vec![true];
    assert_eq!(pick_with(&rows, &gun(MOUNT_LIGHT, 3000.0), &free), 1, "a raiders' station goes for it");
}

#[test]
fn a_gun_told_its_one_target_takes_it_alone_whatever_the_latch_says() {
    let near = (1, 1, Vector3::new(0.0, 400.0, 0.0), false);
    let far = (2, 1, Vector3::new(0.0, 900.0, 0.0), false);
    let rows = rows_with(&[near, far], 0.0);
    let told = PickMount { only: 2, ..gun(MOUNT_RAPID, 3000.0) };
    assert_eq!(pick_with(&rows, &told, &Latch::default()), 2, "its target, though the grid holds fire and another is nearer");
    assert_eq!(pick_with(&rows, &told, &free_against(&[1])), 2, "and no other with the grid weapons free");
    let mut off = free_against(&[1]);
    off.set_off(0, true);
    assert_eq!(pick_with(&rows, &told, &off), 2, "with the grid off too");
    assert_eq!(pick_with(&rows, &gun(MOUNT_RAPID, 3000.0), &off), 0, "which stops a gun under the grid's rules");
    let gone = PickMount { only: 99, ..gun(MOUNT_RAPID, 3000.0) };
    assert_eq!(pick_with(&rows, &gone, &free_against(&[1])), 0, "nothing when its target is not there");
    let none = PickMount { only: -1, ..gun(MOUNT_RAPID, 3000.0) };
    assert_eq!(pick_with(&rows, &none, &free_against(&[1])), 0, "a gun told to take nothing joins no fight");
}

#[test]
fn a_split_twins_second_gun_takes_another_target_than_its_lead_while_there_is_one() {
    let near = Vector3::new(0.0, 600.0, 0.0);
    let far = Vector3::new(400.0, 900.0, 0.0);
    let rows = rows_with(&[(1, 1, near, false), (2, 1, far, false)], 0.0);
    let latch = free_against(&[1]);
    assert_eq!(pick_with(&rows, &gun(MOUNT_LIGHT, 3000.0), &latch), 1, "alone, the nearer");
    let second = PickMount { slot: 1, lead: Some(0), avoid: 1, ..gun(MOUNT_LIGHT, 3000.0) };
    assert_eq!(pick_with(&rows, &second, &latch), 2, "told its lead holds the nearer, the other");
    let rows = rows_with(&[(1, 1, near, false)], 0.0);
    assert_eq!(pick_with(&rows, &second, &latch), 1, "with no other, the same one");
}

#[test]
fn the_pick_gives_a_split_twins_guns_two_targets_and_leaves_the_second_out_of_the_points() {
    let rows = rows_with(&[(1, 1, Vector3::new(0.0, 600.0, 0.0), false), (2, 1, Vector3::new(400.0, 900.0, 0.0), false)], 0.0);
    let mut m = tk::Mounts::default();
    let gun_spec = tk::Gun { range_m: 3000.0, ..tk::Gun::default() };
    // The second gun takes the lower slot, so the pick must still answer for the lead first.
    let other = m.add(1, 1, STATION, 0, Vector3::new(0.0, 52.0, 0.0), Vector3::new(0.0, 1.0, 0.0), 200.0, 3.0, gun_spec);
    let lead = m.add(2, 1, STATION, 0, Vector3::new(0.0, 52.0, 0.0), Vector3::new(0.0, 1.0, 0.0), 200.0, 3.0, gun_spec);
    m.kind[other] = MOUNT_LIGHT;
    m.kind[lead] = MOUNT_LIGHT;
    assert!(m.pair(lead, other));
    let mut job = tk::PickJob::default();
    job.take_from(&m, &tk::Memory::default(), &table(), &tk::own_hull::Hulls::default(), &free_against(&[1]), &[STATION]);
    tk::pick_all(&rows, finder(&rows), 0.0, &mut job, &grid_of(&rows));
    let target = |slot: usize| job.picks.iter().find(|p| p.slot == slot as u32).map(|p| p.target);
    assert_eq!((target(lead), target(other)), (Some(1), Some(2)), "the lead the nearer, the second the other");
    assert_eq!(job.points.iter().map(|p| p.slot as usize).collect::<Vec<_>>(), vec![lead], "one point to aim at a casemate");
    let mut points = Vec::new();
    mount_points(&rows, &finder(&rows), &m, &mut points);
    assert_eq!(points.iter().map(|p| p.slot as usize).collect::<Vec<_>>(), vec![lead]);
    m.remove(lead);
    assert_eq!(m.partner_of(other), None, "a gun whose partner is gone stands alone");
    assert!(!m.follows[other]);
}
