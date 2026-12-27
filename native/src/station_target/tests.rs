use std::collections::HashMap;
use std::sync::Arc;

use godot::builtin::Basis;

use super::*;
use crate::surface::from_packed;

const STATION: i64 = 9;
const SHIP: i64 = 1;

fn v(x: f32, y: f32, z: f32) -> Vector3 {
    Vector3::new(x, y, z)
}

// A station 4 km along z and 200 m wide, a tower 400 m high on its middle.
fn rows() -> Rows {
    let block = |at: [f64; 3], half: [f64; 3]| {
        [0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0].into_iter().chain(at).chain(half).collect::<Vec<f64>>()
    };
    let packed = [block([0.0; 3], [100.0, 50.0, 2000.0]), block([0.0, 250.0, 0.0], [50.0, 200.0, 50.0])].concat();
    Rows {
        body_ids: vec![STATION],
        ids: vec![STATION + 100],
        positions: vec![v(1000.0, 0.0, 0.0)],
        bases: vec![Basis::IDENTITY],
        radii: vec![2100.0],
        rigid: vec![false],
        is_static: vec![false],
        kinds: vec![6],
        roles: vec![crate::rows::ROLE_SURFACE],
        surfaces: Some(Arc::new(HashMap::from([(STATION, Arc::new(from_packed(&packed, 0.0)))]))),
        ..Rows::default()
    }
}

fn gun(slot: u32, z: f32, target: i64) -> AimPoint {
    AimPoint { slot, body: STATION, local: v(0.0, 55.0, z), target }
}

#[test]
fn a_station_is_fought_from_its_skin_and_a_ship_from_its_middle() {
    let mut rows = rows();
    assert!(is_station(&rows, 0));
    assert_eq!(span_m(&rows, 0), 0.0);
    assert_eq!(place(&rows, 0, Some(v(0.0, 50.0, 500.0))), v(1000.0, 50.0, 500.0));
    let (at, off) = skin(&rows, 0, v(1000.0, 1050.0, 1500.0)).expect("it has a hull");
    assert!(distance(at, v(0.0, 50.0, 1500.0)) < 0.1 && (off - 1000.0).abs() < 0.1, "straight below: {at:?}, {off}");
    rows.kinds[0] = 1;
    rows.rigid[0] = true;
    assert!(!is_station(&rows, 0), "a capital is none");
    assert_eq!(span_m(&rows, 0), 2100.0);
    assert_eq!(place(&rows, 0, Some(v(0.0, 50.0, 500.0))), v(1000.0, 0.0, 0.0));
}

#[test]
fn it_aims_at_the_skin_until_a_gun_has_hit_it() {
    let rows = rows();
    let from = v(1000.0, 1050.0, 1500.0);
    let guns = [gun(0, 1400.0, 0), gun(1, 900.0, SHIP), gun(2, 1900.0, SHIP)];
    let on_skin = aim(&rows, 0, from, SHIP, None, false, &guns).expect("the skin");
    assert!(distance(on_skin, v(0.0, 50.0, 1500.0)) < 0.1);
    let on_gun = aim(&rows, 0, from, SHIP, Some(on_skin), true, &guns);
    assert_eq!(on_gun, Some(guns[2].local), "the nearest of those that hold it, not the nearest of all");
    // It keeps that gun when another comes to lie nearer or this one turns to someone else, and leaves it once it is out.
    let later = [gun(0, 1500.0, SHIP), gun(1, 900.0, SHIP), gun(2, 1900.0, 0)];
    assert_eq!(aim(&rows, 0, from, SHIP, on_gun, true, &later), on_gun);
    assert_eq!(aim(&rows, 0, from, SHIP, on_gun, true, &later[..2]), Some(later[0].local));
}

#[test]
fn a_gun_behind_the_stations_own_hull_is_not_aimed_at() {
    let rows = rows();
    // Low over the deck, the tower stands before the far gun.
    let from = v(1000.0, 120.0, 1500.0);
    let guns = [gun(0, -600.0, SHIP)];
    let at = aim(&rows, 0, from, SHIP, None, true, &guns).expect("the skin instead");
    assert_ne!(at, guns[0].local);
    assert_eq!(aim(&rows, 0, v(1000.0, 3000.0, 1500.0), SHIP, None, true, &guns), Some(guns[0].local), "from high over it shows");
}

#[test]
fn a_drifting_ship_keeps_its_point_on_the_skin() {
    let rows = rows();
    let first = aim(&rows, 0, v(1000.0, 1050.0, 1500.0), SHIP, None, false, &[]);
    assert_eq!(aim(&rows, 0, v(1000.0, 1050.0, 1400.0), SHIP, first, false, &[]), first);
    let far = aim(&rows, 0, v(1000.0, 1050.0, -500.0), SHIP, first, false, &[]);
    assert_ne!(far, first, "not from two kilometers on");
}

#[test]
fn only_a_ship_sent_at_the_station_fires_at_it() {
    let rows = rows();
    let at = Some(Vector3::ZERO);
    assert!(sent_at(&rows, 0, STATION, at));
    assert!(!sent_at(&rows, 0, STATION, None) && !sent_at(&rows, 0, 0, at) && !sent_at(&rows, 0, 7, at));
}

#[test]
fn a_line_meets_the_hull_or_goes_by() {
    let rows = rows();
    let from = v(1000.0, 1050.0, 1500.0);
    let at = line_meets(&rows, 0, from, v(0.0, -1.0, 0.0), 1200.0).expect("straight down");
    assert!(distance(at, v(1000.0, 50.0, 1500.0)) < 0.1);
    assert!(line_meets(&rows, 0, from, v(0.0, -1.0, 0.0), 900.0).is_none(), "out of reach");
    assert!(line_meets(&rows, 0, from, v(0.0, 1.0, 0.0), 3000.0).is_none());
}

#[test]
fn a_station_with_a_vital_part_is_attacked_at_its_outer_end_from_every_side() {
    let mut rows = rows();
    let mut surface = rows.surface(0).expect("it has a hull").clone();
    surface.vital = Some(v(0.0, 0.0, 1700.0));
    rows.surfaces = Some(Arc::new(HashMap::from([(STATION, Arc::new(surface))])));
    let guns = [gun(0, 900.0, SHIP)];
    for from in [v(1000.0, 0.0, 6000.0), v(6000.0, 0.0, 0.0), v(1000.0, 0.0, -6000.0)] {
        for hit in [false, true] {
            let at = aim(&rows, 0, from, SHIP, None, hit, &guns).expect("its end");
            assert!(distance(at, v(0.0, 0.0, 2000.0)) < 0.5, "from {from:?}: {at:?}");
        }
    }
}

#[test]
fn a_vital_part_whose_middle_lies_off_the_hull_is_attacked_at_the_end_nearest_it() {
    let mut rows = rows();
    let mut surface = rows.surface(0).expect("it has a hull").clone();
    surface.vital = Some(v(0.0, 400.0, 1700.0)); // over the deck: a part's box is wider than its hull
    rows.surfaces = Some(Arc::new(HashMap::from([(STATION, Arc::new(surface))])));
    let at = aim(&rows, 0, v(1000.0, 0.0, -6000.0), SHIP, None, false, &[]).expect("a point on it");
    assert!((at.y - 50.0).abs() < 0.5 && at.z > 1699.0, "{at:?}");
}

#[test]
fn it_aims_at_the_hull_itself_and_not_at_the_box_round_it() {
    let mut rows = rows();
    let mut surface = rows.surface(0).expect("it has a hull").clone();
    // The deck is a wedge: its box keeps its corners, its hull runs to a point ahead (-z).
    let wedge = [-100.0, -50.0, 2000.0, 100.0, -50.0, 2000.0, 0.0, -50.0, -2000.0, -100.0, 50.0, 2000.0, 100.0, 50.0, 2000.0, 0.0, 50.0, -2000.0];
    let flat: Vec<f64> = [0.0, 6.0].into_iter().chain(wedge).collect();
    crate::surface::add_hulls(&mut surface, &flat);
    rows.surfaces = Some(Arc::new(HashMap::from([(STATION, Arc::new(surface))])));
    // Off the corner the box has and the hull has not, and above it.
    let at = aim(&rows, 0, v(1000.0 + 600.0, 1050.0, -1900.0), SHIP, None, false, &[]).expect("the skin");
    assert!((at.y - 50.0).abs() < 0.1, "on the deck: {at:?}");
    assert!(f64::from(at.x) <= (f64::from(at.z) + 2000.0) / 40.0 + 0.1, "within the wedge: {at:?}");
}
