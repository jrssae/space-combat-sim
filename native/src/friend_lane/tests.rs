// The check for friends in a capital's line of fire, outside its engine-free guard (test builds only).
use godot::builtin::Basis;

use super::*;
use crate::relations::{FRIENDLY, HOSTILE, NEUTRAL};
use crate::rows::{FLAG_DISGUISE_SHIFT, FLAG_RIGID, ROLE_SURFACE};
use crate::surface::from_packed;

const LIVE: u32 = FLAG_RIGID | FLAG_HULL_ACTIVE;
const SPEED: f64 = 2000.0;

fn v(x: f32, y: f32, z: f32) -> Vector3 {
    Vector3::new(x, y, z)
}

// One craft of faction `faction` (0 ours, 1 hostile, 2 neutral) at `at` moving at `velocity`, its radius 8 m.
fn rows_of(at: Vector3, velocity: Vector3, kind: u8, faction: u32, flags: u32) -> Rows {
    Rows {
        body_ids: vec![2],
        ids: vec![5002],
        faction_ix: vec![faction],
        positions: vec![at],
        velocities: vec![velocity],
        bases: vec![Basis::IDENTITY],
        radii: vec![8.0],
        kinds: vec![kind],
        flags: vec![flags],
        rigid: vec![true],
        is_static: vec![false],
        is_mine: vec![false],
        node_count: 1,
        ..Rows::default()
    }
}

// Whether a bolt from the origin along -z at 2 km/s, flying `flight_s`, would meet it.
fn asked(rows: &Rows, target: Option<usize>, flight_s: f64, on: bool) -> bool {
    let table = [
        FRIENDLY, HOSTILE, NEUTRAL, //
        HOSTILE, FRIENDLY, NEUTRAL, //
        NEUTRAL, NEUTRAL, FRIENDLY,
    ];
    let relations = Relations::new(3, &table).expect("three factions");
    let sides = Sides { rows, hull_rows: &[0], relations: &relations, rest: Vector3::ZERO };
    let mut lane = FriendLane::default();
    lane.begin(on);
    lane.meets(&sides, &Asker { faction: 0, own: &[1], target }, Vector3::ZERO, v(0.0, 0.0, -SPEED as f32), flight_s, 1.0)
}

#[test]
fn a_friend_is_in_the_line_within_its_size_and_the_pilots_clearance() {
    // 8 m of craft, 5 m of clearance and the bolt's own 1 m; near the muzzle it has no time to swerve.
    let beside = |x: f32, z: f32| asked(&rows_of(v(x, 0.0, z), Vector3::ZERO, 0, 0, LIVE), None, 1.0, true);
    assert!(beside(0.0, -100.0) && beside(13.9, -100.0));
    assert!(!beside(14.1, -100.0));
    // Half a second on it may have swerved 3.75 m, a second on 15 m.
    assert!(beside(17.7, -1000.0) && !beside(17.8, -1000.0));
    assert!(beside(28.0, -1960.0) && !beside(29.1, -1960.0));
}

#[test]
fn behind_the_muzzle_or_past_the_bolts_way_it_does_not_count() {
    let along = |z: f32| asked(&rows_of(v(0.0, 0.0, z), Vector3::ZERO, 0, 0, LIVE), None, 1.0, true);
    assert!(!along(20.0));
    assert!(along(-1990.0));
    assert!(!along(-2010.0));
}

#[test]
fn a_craft_is_led_over_the_bolts_flight() {
    // 1 000 m off, half a second of flight: 200 m/s across takes it 100 m.
    let moving = |x: f32, speed: f32| asked(&rows_of(v(x, 0.0, -1000.0), v(speed, 0.0, 0.0), 0, 0, LIVE), None, 1.0, true);
    assert!(moving(-100.0, 200.0), "it flies into the line as the bolt gets there");
    assert!(!moving(0.0, 200.0), "it is in the line now, and gone by then");
}

#[test]
fn whoever_is_not_hostile_is_spared_by_what_the_ship_perceives() {
    let of = |kind: u8, faction: u32, flags: u32| asked(&rows_of(v(0.0, 0.0, -1000.0), Vector3::ZERO, kind, faction, flags), None, 1.0, true);
    assert!(of(0, 0, LIVE) && of(0, 2, LIVE), "our own and a neutral");
    assert!(!of(0, 1, LIVE), "never a hostile");
    assert!(of(0, 1, LIVE | (1 << FLAG_DISGUISE_SHIFT)), "but one that passes for our own");
    assert!(of(1, 0, LIVE), "a capital too");
    assert!(!of(1, 0, LIVE | FLAG_HULK), "but not a wreck");
    assert!(!of(6, 0, LIVE), "nor a prop without a surface, such as a buoy");
    assert!(!of(0, 0, FLAG_RIGID), "nor is one out of play");
    let mut piece = rows_of(v(0.0, 0.0, -1000.0), Vector3::ZERO, 0, 0, LIVE);
    piece.ids[0] = piece.body_ids[0];
    assert!(!asked(&piece, None, 1.0, true), "nor a piece of a hull, such as its turning guns");
    assert!(!of(0, 0, LIVE | FLAG_SHELTERED) && !of(0, 0, LIVE | FLAG_TIER));
}

#[test]
fn the_target_itself_never_counts_and_nothing_does_with_friendly_fire_off() {
    let rows = rows_of(v(0.0, 0.0, -1000.0), Vector3::ZERO, 0, 2, LIVE);
    assert!(!asked(&rows, Some(0), 1.0, true));
    assert!(!asked(&rows, None, 1.0, false));
}

#[test]
fn a_mount_counts_its_holds_between_shots() {
    let mut w = Wait::default();
    assert!(w.hold(), "the first is news");
    assert!(!w.hold());
    w.fired();
    w.hold();
    assert_eq!((w.held, w.run, w.longest), (3, 1, 2));
    for _ in 0..WARY_TICKS {
        w.tick();
    }
    assert_eq!((w.wary, w.engaged), (0, i64::from(WARY_TICKS)));
    assert_eq!(sum([w, w].iter()), [6, 360, 2]);
}

// A hull 40 m across and 1 000 m long, along x and centred at `at`, body 2; `kind` 1 a capital, 6 a station.
fn long_hull(at: Vector3, velocity: Vector3, kind: u8, faction: u32) -> Rows {
    let mut rows = rows_of(at, velocity, kind, faction, LIVE);
    rows.radii[0] = 501.0;
    rows.roles = vec![ROLE_SURFACE];
    let volume = [0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 500.0, 20.0, 20.0];
    rows.surfaces = Some(std::sync::Arc::new(std::iter::once((2, std::sync::Arc::new(from_packed(&volume, 0.0)))).collect()));
    rows
}

#[test]
fn a_big_hull_counts_by_its_surface_not_by_its_sphere() {
    for kind in [1, 6] {
        let at = |x: f32, y: f32| asked(&long_hull(v(x, y, -1000.0), Vector3::ZERO, kind, 0), None, 1.0, true);
        assert!(at(0.0, 0.0) && at(480.0, 0.0), "the line goes through it");
        assert!(at(0.0, 25.0), "or within the clearance and the bolt's size");
        assert!(!at(0.0, 27.0), "a long ship just beside the line does not silence the gun");
        assert!(!asked(&long_hull(v(0.0, 0.0, -1000.0), Vector3::ZERO, kind, 1), None, 1.0, true), "a hostile one never");
    }
    // It is led as a craft is, but it does not swerve.
    let drifting = |y: f32, up: f32| asked(&long_hull(v(0.0, y, -1000.0), v(0.0, up, 0.0), 1, 0), None, 1.0, true);
    assert!(drifting(-60.0, 100.0) && !drifting(0.0, 100.0));
}

#[test]
fn a_piece_of_a_friends_hull_counts_and_the_ships_own_never() {
    let mut rows = long_hull(v(0.0, 0.0, -1000.0), Vector3::ZERO, 0, 0);
    rows.ids[0] = rows.body_ids[0];
    assert!(asked(&rows, None, 1.0, true), "a rotating section, a gun that turns");
    let sides = Sides { rows: &rows, hull_rows: &[0], relations: &Relations::default(), rest: Vector3::ZERO };
    let mut lane = FriendLane::default();
    lane.begin(true);
    let mut by = |own: &[i64]| lane.crosses(&sides, &Asker { faction: 0, own, target: None }, Vector3::ZERO, v(0.0, 0.0, -2000.0), 0.0);
    assert!(by(&[1]) && !by(&[1, 2]));
}

#[test]
fn a_gun_beside_a_friends_hull_fires_away_from_it_but_not_into_it() {
    // 3 m off its side, inside the clearance: along it and away it is free, into it it is not.
    let rows = long_hull(v(0.0, 0.0, -23.0), Vector3::ZERO, 1, 0);
    let sides = Sides { rows: &rows, hull_rows: &[0], relations: &Relations::default(), rest: Vector3::ZERO };
    let mut lane = FriendLane::default();
    lane.begin(true);
    let mut to = |at: Vector3| lane.crosses(&sides, &Asker { faction: 0, own: &[1], target: None }, Vector3::ZERO, at, 1.0);
    assert!(!to(v(0.0, 0.0, 2000.0)) && !to(v(2000.0, 0.0, 0.0)));
    assert!(to(v(300.0, 0.0, -2000.0)));
    let inside = lane.crosses(&sides, &Asker { faction: 0, own: &[1], target: None }, v(0.0, 0.0, -10.0), v(0.0, 0.0, 2000.0), 1.0);
    assert!(inside, "nor from inside it, two hulls pushed into one another");
}

#[test]
fn a_turning_part_flies_with_its_ship() {
    // The ship, a small hull far off the line, climbs at 100 m/s; its drum, a body with no velocity of its own, 60 m under the line.
    let mut rows = rows_of(v(0.0, 900.0, -1000.0), v(0.0, 100.0, 0.0), 1, 0, LIVE);
    let drum = long_hull(v(0.0, -60.0, -1000.0), Vector3::ZERO, 0, 0);
    rows.body_ids = vec![5, 2];
    rows.ids = vec![5005, 2];
    rows.faction_ix.push(0);
    rows.positions.push(drum.positions[0]);
    rows.velocities.push(Vector3::ZERO);
    rows.bases.push(Basis::IDENTITY);
    rows.radii.push(501.0);
    rows.kinds.push(0);
    rows.flags.push(FLAG_HULL_ACTIVE);
    rows.rigid.push(false);
    rows.is_static.push(false);
    rows.is_mine.push(false);
    rows.roles = vec![0, ROLE_SURFACE];
    let mut surface = (**drum.surfaces.as_ref().unwrap().get(&2).unwrap()).clone();
    surface.named_by = 5;
    rows.surfaces = Some(std::sync::Arc::new(std::iter::once((2, std::sync::Arc::new(surface))).collect()));
    let sides = Sides { rows: &rows, hull_rows: &[1, 0], relations: &Relations::default(), rest: Vector3::ZERO };
    let mut lane = FriendLane::default();
    lane.begin(true);
    let mut meets = |flight_s: f64| lane.meets(&sides, &Asker { faction: 0, own: &[1], target: None }, Vector3::ZERO, v(0.0, 0.0, -SPEED as f32), flight_s, 1.0);
    assert!(meets(1.0), "half a second on it has climbed into the line");
    assert!(!lane.crosses(&sides, &Asker { faction: 0, own: &[1], target: None }, Vector3::ZERO, v(0.0, 0.0, -2000.0), 1.0), "where it is not yet");
}
