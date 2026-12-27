// A pilot's way round a jumpgate's arms from afar (test builds only).
use super::*;
use crate::gate_rows::tests::gate;

fn ship(position: Vector3, velocity: Vector3) -> Ship {
    Ship { position, velocity, radius: 8.0, a_retro: 30.0, rate_max_x: 1.5, rate_max_y: 1.5, a_rcs_x: 20.0, a_rcs_y: 20.0, tie_hash: 5 }
}

// The wish of a ship at `at` that flies `v`, after the arms.
fn turned(at: Vector3, v: Vector3) -> Vector3 {
    avoid_bars(&gate(Vector3::ZERO), &ship(at, v), &[0], v).v_des
}

#[test]
fn from_afar_it_turns_to_the_side_its_way_leads_by_and_does_not_brake() {
    let v = Vector3::new(-120.0, 0.0, 0.0);
    for (y, sign) in [(810.0, 1.0), (780.0, -1.0)] {
        let to = turned(Vector3::new(1000.0, y, 500.0), v);
        assert!(to.y * sign > 5.0, "from {y}: {to:?}");
        assert!(to.x < -115.0 && to.z.abs() < 1.0, "from {y}: straight on otherwise, {to:?}");
    }
    // End on at it, a little to its left.
    let to = turned(Vector3::new(-20.0, 800.0, 2200.0), Vector3::new(0.0, 0.0, -120.0));
    assert!(to.length() > 118.0 && (to.x.abs() + to.y.abs()) > 5.0, "{to:?}");
}

#[test]
fn a_way_past_an_arm_or_through_the_mouth_is_left_as_it_is() {
    let across = Vector3::new(-120.0, 0.0, 0.0);
    for (at, v) in [
        (Vector3::new(560.0, 880.0, 500.0), across),
        (Vector3::new(560.0, 700.0, 500.0), across),
        (Vector3::new(560.0, 800.0, -200.0), across),
        (Vector3::new(560.0, 800.0, 500.0), scale(across, -1.0)),
        (Vector3::new(0.0, 0.0, -400.0), Vector3::new(0.0, 0.0, 120.0)),
        (Vector3::new(600.0, 600.0, -400.0), Vector3::new(0.0, 0.0, 120.0)),
    ] {
        assert_eq!(turned(at, v), v, "from {at:?}");
    }
}
