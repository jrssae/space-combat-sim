// A pilot and a jumpgate's arms: round them when they stand in its way, straight on through the mouth, and nothing of them far away.
use super::way_out::{Flight, flight, hauler};
use super::*;
use crate::gate_rows::tests::{HALF_LONG, gate};

const DT: f64 = 1.0 / 60.0;
// Far from the station of the other tests.
const GATE: Vector3 = Vector3::new(30_000.0, 0.0, 0.0);

// A pilot on its way from `from` straight through `through` (both in the gate's frame) at `mps`.
fn bound(from: Vector3, through: Vector3, mps: f32, cap: Capability) -> Flight {
    let way = through - from;
    let to = GATE + through + way * 4.0;
    let mut f = flight(GATE + from, way.normalized() * mps, to, cap);
    f.bench.gates = gate(GATE);
    f
}

#[test]
fn a_pilot_goes_round_an_arm_in_its_way() {
    let deep = HALF_LONG as f32;
    let ways = [
        ("across the top arm", Vector3::new(1800.0, 800.0, deep), Vector3::new(0.0, 800.0, deep)),
        ("up along the left arm's side", Vector3::new(-1240.0, -1500.0, 250.0), Vector3::new(-1240.0, 0.0, 300.0)),
        ("at the bottom arm's back end", Vector3::new(0.0, -800.0, 2800.0), Vector3::new(0.0, -800.0, 1200.0)),
        ("at its front end", Vector3::new(0.0, -800.0, -1600.0), Vector3::new(0.0, -800.0, 0.0)),
    ];
    for (named, from, through) in ways {
        for (mps, cap, seconds) in [(120.0, capability(), 40.0), (60.0, hauler(), 90.0)] {
            let mut f = bound(from, through, mps, cap);
            f.seconds = seconds;
            let (least, end) = f.fly();
            assert!(least > 8.0, "{named} at {mps} m/s: it came within {least:.0} m");
            let on = (end - GATE - through).dot((through - from).normalized());
            assert!(on > 1000.0, "{named} at {mps} m/s: it went by, {on:.0} m on");
        }
    }
}

#[test]
fn the_way_through_the_mouth_is_straight() {
    for off in [Vector3::ZERO, Vector3::new(500.0, 300.0, 0.0), Vector3::new(-700.0, -200.0, 0.0)] {
        for back in [-1.0, 1.0] {
            let mut f = bound(off + Vector3::new(0.0, 0.0, 2500.0 * back), off, 120.0, capability());
            for k in 0..1500 {
                f.seconds = DT;
                f.fly();
                assert!(!f.brain.avoiding, "{off:?} from {back}: it avoids something after {:.1} s", f64::from(k) * DT);
            }
        }
    }
}

#[test]
fn a_gate_far_away_is_one_distance_and_no_more() {
    let at = Vector3::new(1000.0, 800.0, 600.0);
    for (away, near) in [(0.0, 1), (6000.0, 0)] {
        let mut f = bound(at + Vector3::new(away, 0.0, 0.0), Vector3::new(0.0, 800.0, 600.0), 120.0, capability());
        let with = f.bench.think(&mut f.brain, 0.0, 0, NEVER, 16);
        assert_eq!(f.bench.scratch.near_gates.len(), near, "{away} m further off: gates whose arms it looks at");
        let mut alone = bound(at + Vector3::new(away, 0.0, 0.0), Vector3::new(0.0, 800.0, 600.0), 120.0, capability());
        alone.bench.gates = Rows::default();
        let without = alone.bench.think(&mut alone.brain, 0.0, 0, NEVER, 16);
        assert_eq!(format!("{:?}", with.flight) == format!("{:?}", without.flight), near == 0, "{away} m further off: it flies as without one");
    }
}
