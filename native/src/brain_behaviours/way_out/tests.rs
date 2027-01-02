use godot::builtin::Vector3;

use super::{LOOK_S, TURNS_KEPT, WayOut};

fn spin(rate: f64) -> Vector3 {
    Vector3::new(0.0, rate as f32, 0.0)
}

#[test]
fn a_swing_that_begins_is_seen_on_every_hull_near() {
    let mut out = WayOut::default();
    for look in 0..4 {
        let now_s = f64::from(look) * LOOK_S;
        for id in 1..=TURNS_KEPT as i64 {
            // Each gathers way at its own pace.
            let gain = 0.1 * id as f64;
            let turn = out.turn_of(id, spin(0.05 + gain * now_s), 500.0, now_s);
            let want = if look == 0 { 0.0 } else { gain };
            assert!((turn.gain - want).abs() < 1e-4, "hull {id} at look {look}: {} for {want}", turn.gain);
        }
    }
}

#[test]
fn the_hull_not_seen_for_the_longest_makes_room() {
    let mut out = WayOut::default();
    for id in 1..=TURNS_KEPT as i64 + 1 {
        out.turn_of(id, spin(0.05), 500.0, 1.0 + 0.01 * id as f64);
    }
    assert!(out.turn_of(2, spin(0.1), 500.0, 1.15).gain > 0.0, "still known");
    assert_eq!(out.turn_of(1, spin(0.1), 500.0, 1.15).gain, 0.0, "new again");
}
