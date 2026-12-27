// The lines that cross ahead, beside the kernel and outside its engine-free guard (test builds only).
use super::*;
use crate::v3::rotated;

fn v(x: f32, y: f32, z: f32) -> Vector3 {
    Vector3::new(x, y, z)
}

const SHIP: Crossing = Crossing { nearest_m: 700.0, apart: Vector3::ZERO, to_point: false };

// Where a ship-frame line from `muzzle` along `way` meets the middle plane.
fn meeting(muzzle: Vector3, way: Vector3) -> Vector3 {
    add(muzzle, crate::v3::scale(way, -muzzle.x / way.x))
}

#[test]
fn both_sides_meet_the_middle_plane_at_the_crossing_and_keep_their_height() {
    for range in [900.0, 2500.0, 6000.0] {
        for muzzle in [v(324.0, -131.0, -220.0), v(-324.0, -131.0, -220.0), v(72.0, 9.0, -550.0)] {
            let way = direction(muzzle, Some(range));
            assert_eq!(way.y, 0.0, "no tilt");
            let at = meeting(muzzle, way);
            assert!((f64::from(at.z) + range).abs() < 0.05, "{muzzle:?} crosses at {at:?}, not {range} m ahead");
            assert_eq!(at.y, muzzle.y);
        }
    }
}

#[test]
fn no_crossing_is_exactly_straight_ahead_and_so_is_a_gun_on_the_middle_line() {
    assert_eq!(direction(v(324.0, -131.0, -220.0), None), v(0.0, 0.0, -1.0));
    assert_eq!(direction(v(0.0, 17.0, -50.0), Some(900.0)), v(0.0, 0.0, -1.0));
    assert_eq!(direction(v(80.0, 0.0, -800.0), Some(700.0)), v(0.0, 0.0, -1.0), "never turned back past its own muzzle");
}

#[test]
fn the_crossing_follows_the_target_and_stops_at_the_hulls_limit() {
    let (basis, origin) = (Basis::IDENTITY, v(1000.0, 50.0, 0.0));
    assert_eq!(SHIP.range_m(&basis, origin, v(1000.0, 50.0, -3000.0)), 3000.0);
    assert_eq!(SHIP.range_m(&basis, origin, v(1400.0, 250.0, -3000.0)), 3000.0, "along the bow only");
    assert_eq!(SHIP.range_m(&basis, origin, v(1000.0, 50.0, -300.0)), 700.0, "too near");
    assert_eq!(SHIP.range_m(&basis, origin, v(1000.0, 50.0, 900.0)), 700.0, "behind");
    let far = direction(v(324.0, 0.0, -220.0), Some(SHIP.range_m(&basis, origin, v(1000.0, 50.0, -1.0e6))));
    assert!(far.x.abs() < 4e-4, "far away the lines tend to parallel");
}

#[test]
fn the_lines_turn_with_the_ship() {
    let up = v(0.0, 1.0, 0.0);
    let turn = |p: Vector3| rotated(p, up, 0.7);
    let basis = Basis::from_cols(turn(v(1.0, 0.0, 0.0)), up, turn(v(0.0, 0.0, 1.0)));
    let origin = v(-300.0, 20.0, 80.0);
    let at = add(origin, turn(v(0.0, -131.0, -2000.0)));
    for x in [324.0, -324.0] {
        let muzzle = v(x, -131.0, -220.0);
        let (start, way) = SHIP.line(&basis, origin, muzzle, Some(SHIP.range_m(&basis, origin, at)));
        let to = sub(at, start);
        let miss = crate::v3::length(sub(to, crate::v3::scale(way, crate::v3::dot(to, way))));
        assert!(miss < 0.05, "the line from {x} passes {miss} m from the target");
    }
}

#[test]
fn guns_high_and_low_that_cross_at_a_point_meet_on_the_bows_line() {
    let corners = Crossing { to_point: true, ..SHIP };
    for muzzle in [v(328.0, 373.0, -360.0), v(-328.0, 373.0, -360.0), v(328.0, -373.0, -360.0), v(-328.0, -373.0, -360.0)] {
        let (start, way) = corners.line(&Basis::IDENTITY, Vector3::ZERO, muzzle, Some(3000.0));
        let at = add(start, crate::v3::scale(way, 2640.0 / -way.z));
        assert!(crate::v3::length(sub(at, v(0.0, 0.0, -3000.0))) < 0.05, "{muzzle:?} passes at {at:?}");
        assert_eq!(corners.line(&Basis::IDENTITY, Vector3::ZERO, muzzle, None).1, v(0.0, 0.0, -1.0), "parallel with no target");
        assert_eq!(corners.beside(muzzle), v(0.0, 0.0, -360.0));
        assert_eq!(SHIP.beside(muzzle), v(0.0, muzzle.y, -360.0));
    }
}

#[test]
fn each_barrel_has_its_own_muzzle() {
    let pair = Crossing { nearest_m: 0.0, apart: v(20.0, 0.0, 0.0), to_point: false };
    assert_eq!(pair.muzzle(v(75.0, 0.0, -300.0), 0, 2), v(65.0, 0.0, -300.0));
    assert_eq!(pair.muzzle(v(75.0, 0.0, -300.0), 1, 2), v(85.0, 0.0, -300.0));
    assert_eq!(pair.muzzle(v(75.0, 0.0, -300.0), 0, 1), v(75.0, 0.0, -300.0));
}

mod pilots;
